#!/usr/bin/env python3
"""Copy CURRENT geometry-driver sources; change only the VM-device allowlist."""
from pathlib import Path
import hashlib,json,subprocess
root=Path(__file__).resolve().parents[1]
source=root/'.scratch/f2fs-userdata-geometry'
work=Path('/home/whyyds/mrr-storage-qemu-v1/current-userdata')
work.mkdir(parents=True,exist_ok=True)
manifest={}
for p in source.iterdir():
    if (p.suffix in ('.c','.h') and not p.name.endswith('.mod.c')) or p.name=='Makefile':
        data=p.read_bytes();out=data
        if p.name=='super.c':
            text=data.decode()
            for old,new in [
                ('!of_machine_is_compatible("huawei,mrr-w29-va")','!of_machine_is_compatible("linux,dummy-virt")'),
                ('strcmp(sb->s_bdev->bd_disk->disk_name, "sda")','strcmp(sb->s_bdev->bd_disk->disk_name, "dm-0")'),
                ('bdev_partno(sb->s_bdev) != 41','bdev_partno(sb->s_bdev) != 0'),
                ('get_start_sect(sb->s_bdev) != 26062848ULL','get_start_sect(sb->s_bdev) != 0ULL'),
                ('bdev_nr_sectors(sb->s_bdev) != 219480064ULL','bdev_nr_sectors(sb->s_bdev) != 2097152ULL')]:
                assert text.count(old)==1,old
                text=text.replace(old,new)
            out=text.encode()
        (work/p.name).write_bytes(out)
        manifest[p.name]={'input':hashlib.sha256(data).hexdigest(),'test':hashlib.sha256(out).hexdigest()}
assert [k for k,v in manifest.items() if v['input']!=v['test']]==['super.c']
(work/'source-manifest.json').write_text(json.dumps(manifest,indent=2))
with (work/'build.log').open('w') as log:
    subprocess.run(['make','-C','/home/whyyds/matepad-linux-kernel',
        'O=/home/whyyds/matepad-linux-build','ARCH=arm64','CROSS_COMPILE=aarch64-linux-gnu-',
        'M='+str(work),'CONFIG_F2FS_FS=m','CONFIG_F2FS_FS_XATTR=y',
        'CONFIG_F2FS_FS_POSIX_ACL=y','CONFIG_F2FS_FS_SECURITY=y','-j8','modules'],
        stdout=log,stderr=subprocess.STDOUT,check=True)
print('Built QEMU-only module with current storage logic')
