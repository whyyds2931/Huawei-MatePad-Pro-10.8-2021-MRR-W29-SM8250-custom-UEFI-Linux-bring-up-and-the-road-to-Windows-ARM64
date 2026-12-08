#!/usr/bin/env python3
"""Extract GPU files by EROFS path, verify split/full ELF, record provenance.

Run in Linux/WSL with a dump.erofs supporting --path and --cat.
"""
import argparse
import json
from pathlib import Path
import subprocess
from validate_qcom_firmware import validate, sha256

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('vendor', type=Path)
ap.add_argument('destination', type=Path)
ap.add_argument('--dump', required=True, type=Path)
args = ap.parse_args()
args.destination.mkdir(parents=True, exist_ok=True)
files = []
for n in ('a650_gmu.bin', 'a650_sqe.fw', 'a650_zap.mdt', 'a650_zap.elf',
          'a650_zap.b00', 'a650_zap.b01', 'a650_zap.b02'):
    p = args.destination/n
    data = subprocess.check_output([str(args.dump), '--path=/firmware/'+n, '--cat', str(args.vendor)])
    if not data:
        raise SystemExit(f'empty file: {n}')
    p.write_bytes(data)
    files.append(dict(path='/vendor/firmware/'+n, bytes=len(data), sha256=sha256(p)))
check = validate(args.destination/'a650_zap.mdt', args.destination/'a650_zap.elf')
manifest = dict(source_image=str(args.vendor), source_sha256=sha256(args.vendor),
                files=files, zap=check, extraction='dump.erofs --path --cat',
                note='Structural validation only. Secure-world authentication and GMU compatibility require device testing.')
(args.destination/'MANIFEST.json').write_text(json.dumps(manifest, indent=2)+'\n')
print(json.dumps(manifest, indent=2))
