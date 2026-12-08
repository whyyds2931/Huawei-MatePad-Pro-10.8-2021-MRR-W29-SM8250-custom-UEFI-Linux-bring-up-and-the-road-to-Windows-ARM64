#!/usr/bin/env python3
"""Build storage maintenance on the exact accepted v12 geometry payload (WSL).

No kernel/DTB/module changes; no flashing. Runtime ELF closure is collected from
the running restored Arch system by collect-storage-runtime.py.
"""
from pathlib import Path
import gzip
import hashlib
import io
import importlib.util
import json
import os
import re
import subprocess
import tarfile

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT/'out/fit-rekey-v12-geometry'
OUT = ROOT/Path(os.environ.get('MRR_STORAGE_OUT','out/storage-v1'))
WORK = OUT/'_work'

def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, ROOT/'scripts'/filename)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m

inspect = module('inspect_cpio', 'inspect-initramfs.py')
fitutil = module('fitutil', 'rekey-arch-fit.py')

def digest(data):
    return hashlib.sha256(data).hexdigest()

def pack(base, replacements):
    raw = gzip.decompress(base)
    entries = {}
    for header, name, body in fitutil.cpio_entries(raw):
        key = name.decode().removeprefix('./')
        if key == 'TRAILER!!!':
            break
        entries[key] = (header, name, body)
    for name, (mode, data) in list(replacements.items()):
        parent = Path(name).parent
        while str(parent) != '.':
            if str(parent) not in entries:
                replacements.setdefault(str(parent), (0o40755, b''))
            parent = parent.parent
    out = bytearray()
    for name in sorted(set(entries) | set(replacements)):
        if name in entries:
            header, cname, body = entries[name]
        else:
            mode, body = replacements[name]
            fields = [0, mode, 0, 0, 1, 0, len(body), 0, 0, 0, 0, len(name)+1, 0]
            header = b'070701' + b''.join(f'{v:08x}'.encode() for v in fields)
            cname = name.encode()
        if name in replacements:
            mode, body = replacements[name]
            header = header[:14] + f'{mode:08x}'.encode() + header[22:]
        header = fitutil.cpio_set_size(header, len(body))
        fitutil.cpio_emit(header, cname, body, out)
    fields = [0,0,0,0,1,0,0,0,0,0,0,11,0]
    fitutil.cpio_emit(b'070701'+b''.join(f'{v:08x}'.encode() for v in fields), b'TRAILER!!!', b'', out)
    return gzip.compress(bytes(out), compresslevel=6, mtime=0)

def main():
    WORK.mkdir(parents=True, exist_ok=True)
    recovery = (BASE/'recovery-v12-geometry-userdata.img').read_bytes()
    assert digest(recovery) == 'c6e6a64fa7c215bb2e8e5caa54e4033fe67dc801188d750f508368cd449ab2ec'
    base_fit = recovery[0x2000000:]
    parts = fitutil.fit_parts(base_fit)
    assert all(digest(blob) == fitutil.fit_hashes(base_fit)[name] for name,blob in parts.items())
    subprocess.run(['aarch64-linux-gnu-gcc','-std=c11','-Os','-static','-Wall','-Wextra','-Werror',
                    str(ROOT/'scripts/mrr-storagectl.c'),'-o',str(WORK/'mrr-storagectl')],check=True)
    subprocess.run(['aarch64-linux-gnu-strip',str(WORK/'mrr-storagectl')],check=True)
    replacements = {'bin/mrr-storagectl':(0o100755,(WORK/'mrr-storagectl').read_bytes())}
    sources = {'bin/mrr-mount-arch':'mount-arch-image.sh', 'bin/mrr-start-arch':'start-arch.sh',
               'bin/mrr-switch-to-arch':'switch-to-arch.sh', 'bin/mrr-unmount-arch':'unmount-arch-image.sh',
               'bin/mrr-prepare-shutdown':'mrr-prepare-shutdown.sh',
               'bin/mrr-storage-shutdown':'mrr-storage-shutdown.sh', 'bin/mrr-resize2fs':'mrr-resize2fs.sh'}
    for member, name in sources.items():
        data = (ROOT/'scripts'/name).read_bytes()
        assert b'\r' not in data, name
        subprocess.run(['sh','-n',str(ROOT/'scripts'/name)],check=True)
        replacements[member]=(0o100755,data)
    with tarfile.open(OUT/'runtime.tar.gz') as tar:
        manifest = json.loads(tar.extractfile('runtime-manifest.json').read())
        for name, info in manifest.items():
            assert name.startswith('opt/mrr-tools/') and '..' not in Path(name).parts
            body=tar.extractfile(name).read()
            assert digest(body)==info['sha256']
            replacements[name]=(0o100755,body)
    ramdisk=pack(parts['images/ramdisk'],replacements)
    (WORK/'ramdisk.img').write_bytes(ramdisk)
    oldtree=inspect.load(BASE/'_work/ramdisk.img')
    newtree=inspect.load(WORK/'ramdisk.img')
    assert set(oldtree)<=set(newtree)
    changed=[name for name in oldtree if oldtree[name]!=newtree[name]]
    assert set(changed)<=set(sources), changed
    for name in oldtree:
        if name.startswith('lib/modules/'):
            assert oldtree[name]==newtree[name]
    kernel_override=os.environ.get('MRR_STORAGE_KERNEL_GZ')
    (WORK/'Image.gz').write_bytes(Path(kernel_override).read_bytes() if kernel_override else parts['images/kernel'])
    (WORK/'board.dtb').write_bytes(parts['images/fdt'])
    its=(BASE/'_work/fit.its').read_text()
    its=its.replace(str(BASE/'_work'),str(WORK))
    its=its.replace('v12 dynamic userdata UUID and geometry-locked F2FS','storage-v1 on accepted v12 geometry')
    (WORK/'fit.its').write_text(its)
    subprocess.run([str(ROOT/'build/u-boot-2026.10/tools/mkimage'),'-f',str(WORK/'fit.its'),str(WORK/'fit.img')],check=True)
    fit=(WORK/'fit.img').read_bytes()
    assert len(fit)<=0x4000000
    check=fitutil.fit_parts(fit)
    assert check['images/fdt']==parts['images/fdt']
    assert all(digest(blob)==fitutil.fit_hashes(fit)[name] for name,blob in check.items())
    result=recovery[:0x2000000]+fit
    result+=bytes(0x6000000-len(result))
    (OUT/'recovery-storage-v1.img').write_bytes(result)
    report={'base_recovery':digest(recovery),'recovery':digest(result),'kernel':digest(check['images/kernel']),
            'dtb':digest(parts['images/fdt']),'ramdisk':digest(ramdisk),'fit_bytes':len(fit),
            'changed':changed,'added':sorted(set(newtree)-set(oldtree)),
            'status':'candidate; device expansion NOT performed'}
    (OUT/'manifest.json').write_text(json.dumps(report,indent=2)+'\n')
    (OUT/'SHA256SUMS').write_text(digest(result)+'  recovery-storage-v1.img\n')
    package_desktop()
    print(json.dumps(report,indent=2))

def package_desktop():
    desktop={'mrr-storagectl':(WORK/'mrr-storagectl').read_bytes()}
    for name in ('install-mrr-storage.sh','mrr-storage-monitor.py','mrr-switch-system.sh','mrr-set-boot-target.py'):
        desktop[name]=(ROOT/'scripts'/name).read_bytes()
    for name in ('mrr-storage-monitor.service','mrr-storage-monitor.timer'):
        desktop[name]=(ROOT/'config/systemd'/name).read_bytes()
    desktop['SHA256SUMS']=''.join(digest(data)+'  '+name+'\n' for name,data in sorted(desktop.items())).encode()
    with tarfile.open(OUT/'desktop.tar.gz','w:gz') as tar:
        for name,data in desktop.items():
            item=tarfile.TarInfo(name);item.size=len(data)
            item.mode=0o644 if name.endswith(('.service','.timer')) or name=='SHA256SUMS' else 0o755
            tar.addfile(item,io.BytesIO(data))

if __name__=='__main__':
    import sys
    if sys.argv[1:]==['--desktop-only']:package_desktop()
    elif sys.argv[1:]:raise SystemExit('usage: build-storage-v1.py [--desktop-only]')
    else:main()
