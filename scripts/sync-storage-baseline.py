#!/usr/bin/env python3
"""Import the accepted v12 initramfs scripts, keeping pre-existing source copies.

Explicit one-time source synchronization; never touches a device or disk image.
"""
from pathlib import Path
import hashlib
import importlib.util
import json

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'out/fit-rekey-v12-geometry'
BACKUP = ROOT / 'out/storage-v1-source-baseline'
spec = importlib.util.spec_from_file_location('inspect_ramdisk', ROOT/'scripts/inspect-initramfs.py')
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

def main():
    recovery = BASE/'recovery-v12-geometry-userdata.img'
    assert hashlib.sha256(recovery.read_bytes()).hexdigest() == 'c6e6a64fa7c215bb2e8e5caa54e4033fe67dc801188d750f508368cd449ab2ec'
    if BACKUP.exists():
        raise SystemExit('Baseline already synchronized; refusing to overwrite later implementation')
    BACKUP.mkdir()
    tree = mod.load(BASE/'_work/ramdisk.img')
    mapping = {'bin/mrr-mount-arch':'scripts/mount-arch-image.sh',
               'bin/mrr-start-arch':'scripts/start-arch.sh',
               'bin/mrr-switch-to-arch':'scripts/switch-to-arch.sh',
               'bin/mrr-unmount-arch':'scripts/unmount-arch-image.sh'}
    manifest = {}
    for member, relative in mapping.items():
        destination = ROOT/relative
        old = destination.read_bytes()
        (BACKUP/destination.name).write_bytes(old)
        body = tree[member][1]
        destination.write_bytes(body)
        manifest[relative] = {'before':hashlib.sha256(old).hexdigest(),
                              'baseline':hashlib.sha256(body).hexdigest(), 'member':member}
    (BACKUP/'manifest.json').write_text(json.dumps(manifest, indent=2)+'\n')
    print(json.dumps(manifest, indent=2))

if __name__ == '__main__':
    main()
