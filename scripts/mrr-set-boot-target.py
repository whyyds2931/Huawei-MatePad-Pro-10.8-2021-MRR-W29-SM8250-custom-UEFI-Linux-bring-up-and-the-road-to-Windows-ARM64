#!/usr/bin/python3
"""Board-specific BCB selection. Preserve every byte outside command[32]."""
import fcntl
import hashlib
import os
from pathlib import Path
import stat
import sys
import uuid

SIZE=2*1024**2

def command_for(before, target):
    if len(before)!=SIZE:
        raise ValueError('Unexpected misc length')
    old=before[:32].rstrip(b'\0')
    if old not in (b'',b'boot-recovery',b'boot-erecovery'):
        raise ValueError('Unrecognized BCB command; refusing to clear another operation')
    if target not in ('linux','harmonyos'):
        raise ValueError('Expected linux or harmonyos')
    return (b'boot-recovery' if target=='linux' else b'').ljust(32,b'\0')

def main():
    if len(sys.argv)!=2 or os.geteuid()!=0:
        raise SystemExit('usage (root): mrr-set-boot-target linux|harmonyos')
    if b'huawei,mrr-w29-va\0' not in Path('/proc/device-tree/compatible').read_bytes():
        raise SystemExit('Wrong board')
    device=Path('/dev/disk/by-partlabel/misc').resolve(strict=True)
    fd=os.open(device,os.O_RDWR|os.O_CLOEXEC|os.O_NOFOLLOW)
    try:
        ds=os.fstat(fd)
        if not stat.S_ISBLK(ds.st_mode): raise RuntimeError('misc is not a block device')
        info=Path(f'/sys/dev/block/{os.major(ds.st_rdev)}:{os.minor(ds.st_rdev)}')
        if int((info/'start').read_text())!=75840 or int((info/'size').read_text())!=4096:
            raise RuntimeError('misc geometry mismatch')
        if 'PARTNAME=misc' not in (info/'uevent').read_text().splitlines():
            raise RuntimeError('misc partition label mismatch')
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        before=os.pread(fd,SIZE,0)
        command=command_for(before,sys.argv[1])
        if before[:32]==command:
            print('Boot target already selected');return
        directory=Path('/var/lib/mrr-storage/boot-state')
        directory.mkdir(mode=0o700,parents=True,exist_ok=True)
        ds=directory.lstat()
        if not stat.S_ISDIR(ds.st_mode) or ds.st_uid!=0 or ds.st_mode&0o077:
            raise RuntimeError('Unsafe boot-state directory')
        backup=directory/('misc-'+uuid.uuid4().hex+'.bin')
        bfd=os.open(backup,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
        with os.fdopen(bfd,'wb') as f:
            f.write(before);f.flush();os.fsync(f.fileno())
        dfd=os.open(directory,os.O_RDONLY|os.O_DIRECTORY)
        try: os.fsync(dfd)
        finally: os.close(dfd)
        if os.pread(fd,SIZE,0)!=before: raise RuntimeError('misc changed concurrently')
        if os.pwrite(fd,command,0)!=32: raise RuntimeError('Short BCB write')
        os.fsync(fd)
        after=os.pread(fd,SIZE,0)
        if after!=command+before[32:]:
            raise RuntimeError('BCB readback differs; backup retained; do not reboot')
        print(f'Selected {sys.argv[1]}; changed command[32] only; backup {backup}; original sha256 {hashlib.sha256(before).hexdigest()}')
    finally: os.close(fd)

if __name__=='__main__':main()
