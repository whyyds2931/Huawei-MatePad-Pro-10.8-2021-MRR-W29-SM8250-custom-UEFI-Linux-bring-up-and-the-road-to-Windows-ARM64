#!/usr/bin/env python3
"""Build the explicit MRR-W29 userdata writer from the validated COW sources.

The COW module stays unchanged. This separate module only accepts this board,
partition geometry and UUID. RW requires enable_userdata_write=1; clean CP,
journal bounds, CRC checks and the remount refusal are inherited unchanged.
"""
from pathlib import Path
import shutil
import subprocess
import sys

kernel, build, cow, work, output = map(Path, sys.argv[1:])
if work.exists():
    raise SystemExit('Use a fresh isolated build directory')
work.mkdir(parents=True)
for path in cow.iterdir():
    if (path.suffix in ('.c', '.h') and not path.name.endswith('.mod.c')) or path.name == 'Makefile':
        shutil.copy2(path, work / path.name)

def edit(name, old, new):
    path = work / name
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f'Unexpected source context: {name}: {old[:60]}')
    path.write_text(text.replace(old, new))

edit('super.c', '''#include "f2fs.h"
static unsigned int mrr_cow_major;
static unsigned int mrr_cow_minor;
module_param(mrr_cow_major, uint, 0400);
module_param(mrr_cow_minor, uint, 0400);''', '''#include "f2fs.h"
#include <linux/of.h>
static bool enable_userdata_write;
module_param(enable_userdata_write, bool, 0400);
MODULE_PARM_DESC(enable_userdata_write, "Explicitly allow writes to identified MRR-W29 userdata");''')

# Keep a low-noise mount trace in the module.  The Huawei checkpoint can be
# read-only mountable while mainline's writable curseg validation rejects it;
# these messages identify the first failing segment-manager phase without
# changing validation or write ordering.
edit('f2fs.h', '#ifndef _LINUX_F2FS_H', '''#ifndef _LINUX_F2FS_H
extern bool mrr_userdata_diag;''')
edit('super.c', 'static bool enable_userdata_write;\n',
     'bool mrr_userdata_diag = true;\nmodule_param_named(diag, mrr_userdata_diag, bool, 0400);\nMODULE_PARM_DESC(diag, "Log Huawei userdata segment-manager phases");\nstatic bool enable_userdata_write;\n')
edit('segment.c', '''\terr = build_sit_info(sbi);
\tif (err)
\t\treturn err;
\terr = build_free_segmap(sbi);
\tif (err)
\t\treturn err;
\terr = build_curseg(sbi);
\tif (err)
\t\treturn err;

\t/* reinit free segmap based on SIT */
\terr = build_sit_entries(sbi);
\tif (err)
\t\treturn err;

\tinit_free_segmap(sbi);
\terr = build_dirty_segmap(sbi);
\tif (err)
\t\treturn err;

\terr = sanity_check_curseg(sbi);
\tif (err)
\t\treturn err;''', '''\tif (mrr_userdata_diag)
\t\tf2fs_info(sbi, "MRR userdata CP flags=0x%x pack=%u nat_journal=%u sit_journal=%u readonly=%d",
\t\t\tle32_to_cpu(ckpt->ckpt_flags),
\t\t\tle32_to_cpu(ckpt->cp_pack_total_block_count),
\t\t\tsbi->nat_journal_entries, sbi->sit_journal_entries,
\t\t\tf2fs_is_readonly(sbi));
\terr = build_sit_info(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata build_sit_info failed: %d", err);
\t\treturn err;
\t}
\terr = build_free_segmap(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata build_free_segmap failed: %d", err);
\t\treturn err;
\t}
\terr = build_curseg(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata build_curseg failed: %d", err);
\t\treturn err;
\t}
\tif (mrr_userdata_diag)
\t\tf2fs_info(sbi, "MRR userdata curseg restored nat=%u sit=%u",
\t\t\tnats_in_cursum(CURSEG_I(sbi, CURSEG_HOT_DATA)->journal),
\t\t\tsits_in_cursum(CURSEG_I(sbi, CURSEG_COLD_DATA)->journal));

\t/* reinit free segmap based on SIT */
\terr = build_sit_entries(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata build_sit_entries failed: %d", err);
\t\treturn err;
\t}

\tinit_free_segmap(sbi);
\terr = build_dirty_segmap(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata build_dirty_segmap failed: %d", err);
\t\treturn err;
\t}

\terr = sanity_check_curseg(sbi);
\tif (err) {
\t\tif (mrr_userdata_diag) f2fs_err(sbi, "MRR userdata sanity_check_curseg failed: %d", err);
\t\treturn err;
\t}''')
edit('super.c', '''/* Experimental writer: accept only explicitly selected dm test disk.
	 * Never accept a physical disk, even if parameters point to one. */
	if (!mrr_cow_major || MAJOR(sb->s_dev) != mrr_cow_major ||
	    MINOR(sb->s_dev) != mrr_cow_minor ||
	    strncmp(sb->s_bdev->bd_disk->disk_name, "dm-", 3))
		return -EPERM;''', '''/* Dedicated installation module: fixed board, partition and geometry.
	 * The raw-superblock UUID is checked below before filesystem setup. */
	if (!of_machine_is_compatible("huawei,mrr-w29-va") ||
	    strcmp(sb->s_bdev->bd_disk->disk_name, "sda") ||
	    bdev_partno(sb->s_bdev) != 41 ||
	    get_start_sect(sb->s_bdev) != 26062848ULL ||
	    bdev_nr_sectors(sb->s_bdev) != 219480064ULL)
		return -ENODEV;
	if (!sb_rdonly(sb) && !enable_userdata_write)
		return -EROFS;''')
edit('super.c', 'EXPERIMENTAL Huawei F2FS COW-only compatibility writer',
     'MRR-W29 identified-userdata Huawei F2FS compatibility writer')
for name in ('Makefile', 'super.c'):
    path = work / name
    path.write_text(path.read_text().replace('f2fs_mrr_cow', 'f2fs_mrr_userdata')
                    .replace('mrr_f2fs_cow', 'mrr_f2fs_userdata'))
edit('segment.c', 'MRR COW experiment appended %s journal:', 'MRR userdata appended %s journal:')
make_args = ['make', '-C', str(kernel), 'O='+str(build), 'ARCH=arm64',
                'CROSS_COMPILE=aarch64-linux-gnu-', 'M='+str(work), 'CONFIG_F2FS_FS=m',
                'CONFIG_F2FS_FS_XATTR=y', 'CONFIG_F2FS_FS_POSIX_ACL=y', 'CONFIG_F2FS_FS_SECURITY=y',
                '-j8', 'modules']
subprocess.run(make_args, check=True)
shutil.copy2(work / 'f2fs_mrr_userdata.ko', output)
