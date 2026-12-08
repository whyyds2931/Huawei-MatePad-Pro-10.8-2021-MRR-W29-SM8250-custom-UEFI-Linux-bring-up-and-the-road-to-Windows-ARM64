#!/usr/bin/env python3
"""Build an isolated, strictly read-only Huawei checkpoint/journal reader.

Does not patch the main kernel tree or enable writes to any filesystem.
The generated filesystem rejects writable media, writable mounts, remounts,
and UUIDs other than the already identified MRR-W29 userdata filesystem.
"""
from pathlib import Path
import re
import shutil
import subprocess
import sys

kernel, build, work, output = map(Path, sys.argv[1:])
if work.exists():
    raise SystemExit('Use a new isolated module directory')
work.mkdir(parents=True)
for path in (kernel / 'fs/f2fs').iterdir():
    if path.suffix in ('.c', '.h') or path.name == 'Makefile':
        shutil.copy2(path, work / path.name)
header = (kernel / 'include/linux/f2fs_fs.h').read_text()
flags = {'CP_RESIZEFS_FLAG': '0x00008000', 'CP_DISABLED_QUICK_FLAG': '0x00010000',
         'CP_DISABLED_FLAG': '0x00004000', 'CP_QUOTA_NEED_FSCK_FLAG': '0x00001000',
         'CP_LARGE_NAT_BITMAP_FLAG': '0x00002000'}
for key, value in flags.items():
    header, count = re.subn(r'(#define\s+' + key + r'\s+)0x[0-9a-fA-F]+',
                           lambda m: m[1] + value, header)
    assert count == 1, key
header += '\n#define CP_APPEND_NAT_FLAG 0x00000800\n#define CP_APPEND_SIT_FLAG 0x00000400\n'
(work / 'mrr_f2fs_fs.h').write_text(header)
for path in work.iterdir():
    if path.suffix in ('.c', '.h') and path.name != 'mrr_f2fs_fs.h':
        path.write_text(path.read_text().replace('#include <linux/f2fs_fs.h>',
                                                '#include "mrr_f2fs_fs.h"'))

def edit(name, old, new):
    path = work / name
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f'Unexpected source context: {name}: {old[:80]}')
    path.write_text(text.replace(old, new))

makefile = (work / 'Makefile').read_text().replace('+= f2fs.o', '+= f2fs_mrr_ro.o').replace('f2fs-', 'f2fs_mrr_ro-')
(work / 'Makefile').write_text(makefile)
edit('super.c', 'try_onemore:\n\terr = -EINVAL;', '''/* Two independent read-only guards, before filesystem initialization. */
	if (!sb_rdonly(sb) || !bdev_read_only(sb->s_bdev))
		return -EROFS;
try_onemore:
	err = -EINVAL;''')
edit('super.c', '\tsb->s_fs_info = sbi;\n\tsbi->raw_super = raw_super;', '''{
		static const u8 mrr_uuid[16] = {
			0xf9,0xcc,0x36,0x8c,0xcf,0xb2,0x41,0xdf,
			0x89,0x48,0xcd,0x34,0xb2,0xe7,0x39,0xda
		};
		if (memcmp(raw_super->uuid, mrr_uuid, sizeof(mrr_uuid))) {
			kfree(raw_super);
			err = -ENODEV;
			goto free_sbi;
		}
	}
	sb->s_fs_info = sbi;
	sbi->raw_super = raw_super;''')
edit('super.c', '\treturn __f2fs_remount(fc, sb);', '''/* Never allow this diagnostic filesystem to be remounted writable. */
	if (sb->s_type)
		return -EROFS;
	return __f2fs_remount(fc, sb);''')
edit('super.c', '\t.name\t\t= "f2fs",', '\t.name\t\t= "mrr_f2fs_ro",')
edit('super.c', 'MODULE_ALIAS_FS("f2fs");', 'MODULE_ALIAS_FS("mrr_f2fs_ro");')
# Keep the on-disk summary size unchanged. Only the in-memory journal gets
# capacity for the extra page, exactly as the vendor's hw_f2fs reader does.
edit('segment.c', 'sbi->sum_journal_size, GFP_KERNEL);',
     'sbi->sum_journal_size + F2FS_BLKSIZE, GFP_KERNEL);')
append_reader = r'''
/* Huawei CP_APPEND_* blocks follow cp_pack_total_block_count.  This mirrors
 * fs/hw_f2fs from the MRR-W29 open-source drop: the extra journal pages are
 * part of the checkpoint format, not a reason to reject an otherwise valid
 * checkpoint.  In particular, do not require CP_UMOUNT_FLAG here.  Huawei
 * can leave a perfectly readable checkpoint without that bit after a
 * userspace-only shutdown; roll-forward/recovery policy is handled by the
 * mount options later in f2fs_fill_super(). */
static int mrr_restore_append_journal(struct f2fs_sb_info *sbi)
{
	struct f2fs_checkpoint *cp = F2FS_CKPT(sbi);
	unsigned int flags = le32_to_cpu(cp->ckpt_flags);
	unsigned int pack = le32_to_cpu(cp->cp_pack_total_block_count);
	unsigned int append = !!(flags & CP_APPEND_NAT_FLAG) + !!(flags & CP_APPEND_SIT_FLAG);
	block_t block = __start_cp_addr(sbi) + pack;
	int types[] = { CURSEG_HOT_DATA, CURSEG_COLD_DATA };
	unsigned int masks[] = { CP_APPEND_NAT_FLAG, CP_APPEND_SIT_FLAG };
	unsigned int widths[] = { sizeof(struct nat_journal_entry), sizeof(struct sit_journal_entry) };
	unsigned int i;

	BUILD_BUG_ON(CP_LARGE_NAT_BITMAP_FLAG != 0x2000);
	if (pack + append > BLKS_PER_SEG(sbi))
		return -EFSCORRUPTED;
	for (i = 0; i < 2; i++) {
		struct f2fs_journal *journal = CURSEG_I(sbi, types[i])->journal;
		unsigned int base = (sbi->sum_journal_size - 2) / widths[i];
		unsigned int extra = F2FS_BLKSIZE / widths[i];
		unsigned int count = i ? sits_in_cursum(journal) : nats_in_cursum(journal);
		struct folio *folio;
		if (count > base + ((flags & masks[i]) ? extra : 0))
			return -EFSCORRUPTED;
		if (!(flags & masks[i]))
			continue;
		folio = f2fs_get_meta_folio(sbi, block++);
		if (IS_ERR(folio))
			return PTR_ERR(folio);
		memcpy((u8 *)journal + 2 + base * widths[i],
		       folio_address(folio), extra * widths[i]);
		f2fs_folio_put(folio, true);
		f2fs_info(sbi, "MRR Huawei appended %s journal: %u entries (flags=0x%x pack=%u)",
			  i ? "SIT" : "NAT", count, flags, pack);
	}
	return 0;
}

'''.replace('\\t', '\t')
# The literal above uses actual C tab escapes in a raw string.
append_reader = append_reader.replace('\\t', '\t')
edit('segment.c', 'static int restore_curseg_summaries(struct f2fs_sb_info *sbi)',
     append_reader + 'static int restore_curseg_summaries(struct f2fs_sb_info *sbi)')
edit('segment.c', '''	/* sanity check for summary blocks */
	if (nats_in_cursum(nat_j) > sbi->nat_journal_entries ||
			sits_in_cursum(sit_j) > sbi->sit_journal_entries) {''', '''	err = mrr_restore_append_journal(sbi);
	if (err)
		return err;
	/* Counts were checked against flags and actual allocated journal sizes. */
	if (nats_in_cursum(nat_j) > sbi->nat_journal_entries + F2FS_BLKSIZE / sizeof(struct nat_journal_entry) ||
			sits_in_cursum(sit_j) > sbi->sit_journal_entries + F2FS_BLKSIZE / sizeof(struct sit_journal_entry)) {''')
make_args = ['make', '-C', str(kernel), 'O='+str(build), 'ARCH=arm64',
                'CROSS_COMPILE=aarch64-linux-gnu-', 'M='+str(work), 'CONFIG_F2FS_FS=m',
                '-j8', 'modules']
subprocess.run(make_args, check=True)
shutil.copy2(work / 'f2fs_mrr_ro.ko', output)
print('Built read-only MRR filesystem reader:', output)
