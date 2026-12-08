#!/usr/bin/env python3
"""Build and run isolated ARM64/Huawei-F2FS lifecycle tests. WSL root only."""
from pathlib import Path
import gzip
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import time

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location('builder',ROOT/'scripts/build-storage-v1.py')
b=importlib.util.module_from_spec(spec);spec.loader.exec_module(b)
LAB=Path('/home/whyyds/mrr-storage-qemu-v1')
STORAGE_OUT=Path(os.environ.get('MRR_STORAGE_OUT',ROOT/'out/storage-v1'))
LAB.mkdir(exist_ok=True)
work=Path(tempfile.mkdtemp(prefix='run-',dir=LAB))
staging=work/'seed';staging.mkdir()
for d in ('bin','lib','sbin','usr/lib/systemd','etc','run','dev','proc','sys','tmp','var/log'):
    (staging/d).mkdir(parents=True,exist_ok=True)
base=ROOT/'out/fit-rekey-v12-geometry/_work/ramdisk.img'
tree=b.inspect.load(base)
(staging/'bin/busybox').write_bytes(tree['bin/busybox'][1]);(staging/'bin/busybox').chmod(0o755)
(staging/'bin/sh').symlink_to('busybox')
for name in ('lib/ld-musl-aarch64.so.1','lib/libc.musl-aarch64.so.1'):
    key=name
    while tree[key][0] & 0o170000 == 0o120000:
        dest=tree[key][1].decode()
        key=dest.lstrip('/') if dest.startswith('/') else str(Path(key).parent/dest)
    (staging/name).write_bytes(tree[key][1]);(staging/name).chmod(0o755)
(staging/'sentinel').write_text('MRR_STORAGE_SENTINEL\n')
(staging/'etc/os-release').write_text('ID=archarm\nPRETTY_NAME="MRR test fixture"\n')
(staging/'etc/mrr-arch-image').write_text('MRR_ARCH_IMAGE_V1\n')
subprocess.run(['aarch64-linux-gnu-gcc','-static','-Os',str(ROOT/'tests/storage-qemu-pid1.c'),'-o',str(staging/'sbin/init')],check=True)
shutil.copy2(staging/'sbin/init',staging/'usr/lib/systemd/systemd')
fixture=work/'fixture.img'
with fixture.open('wb') as f:f.truncate(64*1024**2)
subprocess.run(['mkfs.ext4','-q','-F','-O','^metadata_csum_seed',
                '-U','2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60','-L','ARCHROOT','-d',str(staging),str(fixture)],check=True)
testbin=work/'storage-test'
subprocess.run(['aarch64-linux-gnu-gcc','-static','-Os','-Wall','-Wextra','-Werror','-DMRR_STORAGE_TEST',
                str(ROOT/'scripts/mrr-storagectl.c'),'-o',str(testbin)],check=True)
shutdown=(ROOT/'scripts/mrr-storage-shutdown.sh').read_text()
shutdown=shutdown.replace('/dev/sd*[0-9])','/dev/vda|/dev/dm-0)')
shutdown=shutdown.replace('[ "$("$bb" cat "/sys/class/block/$name/start")" = 26062848 ]', '[ "$name" = vda ] || [ "$name" = dm-0 ]')
shutdown=shutdown.replace('= 219480064 ]','= 2097152 ]')
assert '26062848' not in shutdown and '219480064' not in shutdown
replacements={'init':(0o100755,(ROOT/'tests/storage-qemu-init.sh').read_bytes()),
              'fixture.img':(0o100600,fixture.read_bytes()),
              'bin/mrr-storage-test':(0o100755,testbin.read_bytes()),
              'bin/mrr-storage-shutdown':(0o100755,shutdown.encode()),
              'usr/sbin/e2fsck':tree['bin/e2fsck'],
              'usr/sbin/resize2fs':(0o100755,(ROOT/'scripts/mrr-resize2fs.sh').read_bytes())}
labroot=Path('/home/whyyds/mrr-fs-roundtrip-lab/root')
for name in ('sbin/dmsetup','usr/lib/libdevmapper.so.1.02'):
    replacements[name]=(0o100755,(labroot/name).read_bytes())
replacements['modules/dm-mod.ko']=(0o100644,Path('/home/whyyds/matepad-linux-build/drivers/md/dm-mod.ko').read_bytes())
replacements['modules/f2fs_mrr_userdata.ko']=(0o100644,(LAB/'current-userdata/f2fs_mrr_userdata.ko').read_bytes())
ram=b.pack((STORAGE_OUT/'_work/ramdisk.img').read_bytes(),replacements)
(work/'initrd.img').write_bytes(ram)
disk=work/'fixture-outer.img'
subprocess.run(['cp','--sparse=always','/home/whyyds/mrr-fs-roundtrip-lab/base.img',str(disk)],check=True)
kernel='/home/whyyds/matepad-linux-build/arch/arm64/boot/Image'
for stage in ('grow','verify','vendor-verify','crash-after-truncate','recover','crash-after-resize','recover'):
    kernel='/home/whyyds/matepad-linux-build/arch/arm64/boot/Image'
    if stage=='vendor-verify':
        kernel='/home/whyyds/mrr-vendor-fs-qemu-build/arch/arm64/boot/Image'
    log=work/(stage+'.log')
    cmd=['qemu-system-aarch64','-machine','virt','-cpu','cortex-a57','-m','1536','-smp','2',
         '-display','none','-monitor','none','-serial','stdio','-nic','none','-no-reboot',
         '-kernel',kernel,'-initrd',str(work/'initrd.img'),'-append',
         f'console=ttyAMA0 rdinit=/init panic=5 mrr.stage={"verify" if stage=="vendor-verify" else stage}',
         '-drive',f'if=none,file={disk},format=raw,id=fixture',
         '-device','virtio-blk-device,drive=fixture,logical_block_size=4096,physical_block_size=4096']
    print('RUN',stage,str(log),flush=True)
    with log.open('wb') as f:
        if stage.startswith('crash-'):
            process=subprocess.Popen(cmd,stdout=f,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL)
            try:
                deadline=time.monotonic()+90
                while process.poll() is None and time.monotonic()<deadline:
                    if b'MRR_STORAGE_POWER_CUT_READY:' in log.read_bytes():
                        process.kill();process.wait(timeout=10);break
                    time.sleep(.1)
                else: raise RuntimeError('Power-cut checkpoint not reached')
            finally:
                if process.poll() is None:process.kill();process.wait(timeout=10)
            print('PASS power cut',stage,flush=True)
            continue
        subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,stdin=subprocess.DEVNULL,timeout=180,check=True)
    text=log.read_text(errors='replace')
    wanted=['MRR_STORAGE_QEMU_GROW_PASS','MRR_STORAGE_QEMU_SWITCH_ROOT_PASS','MRR_STORAGE_SHUTDOWN_CLEAN'] if stage=='grow' else ['MRR_STORAGE_QEMU_VERIFY_PASS']
    if not all(s in text for s in wanted) or 'MRR_STORAGE_QEMU_FAIL' in text or 'SHUTDOWN_FAILED' in text:
        print(text[-9000:]);raise SystemExit('FAIL '+str(log))
    print('PASS',stage,flush=True)
(STORAGE_OUT/'qemu-result.txt').write_text('PASS Huawei F2FS grow with backup / real systemd switch-root / ordered teardown / vendor remount / two VM power cuts and explicit recovery\n'+str(work)+'\n'+b.digest((STORAGE_OUT/'recovery-storage-v1.img').read_bytes())+'\n')
