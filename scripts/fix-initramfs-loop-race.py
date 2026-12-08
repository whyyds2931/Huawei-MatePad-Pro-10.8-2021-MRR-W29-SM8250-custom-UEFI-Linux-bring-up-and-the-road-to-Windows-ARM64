#!/usr/bin/env python3
"""Defer ESP diagnostic loop allocation until after the Arch handoff attempt."""
import gzip
import subprocess
import tempfile
from pathlib import Path

base=Path('/mnt/c/Users/聆语/matepad-mic4/initramfs-dual-sync6-primary-audio1-sleepfix1.img')
out=Path('/mnt/c/Users/聆语/matepad-usb7/initramfs-mic4-loopfix.img')
with tempfile.TemporaryDirectory(prefix='mrr-usb7-init-') as tmp:
    work=Path(tmp)
    subprocess.run(['cpio','-idm','--quiet','--no-absolute-filenames'],cwd=work,
                   input=gzip.decompress(base.read_bytes()),check=True)
    p=work/'init'
    original=p.read_text()
    start=original.index('# Persist to the disposable test ESP only')
    end=original.index('# USB g_serial is built into',start)
    block=original[start:end]
    s=original[:start]+original[end:]
    marker='if /bin/mrr-start-arch; then\n  exec /bin/mrr-switch-to-arch\nfi\n'
    assert s.count(marker)==1
    s=s.replace(marker,marker+'# Allocate diagnostic loop devices only after Arch has failed.\n'+block)
    p.write_text(s)
    subprocess.run(['sh','-n',str(p)],check=True)
    # Only /init is changed. Preserve all modules and other initramfs files.
    archive=subprocess.run('find . -print0 | cpio --null -o -H newc --quiet',
                           shell=True,cwd=work,check=True,stdout=subprocess.PIPE).stdout
    out.write_bytes(gzip.compress(archive,mtime=0))
    Path('/mnt/h/matepad-linux/.scratch/usb7-loopfix-init').write_text(s)
print(out)
