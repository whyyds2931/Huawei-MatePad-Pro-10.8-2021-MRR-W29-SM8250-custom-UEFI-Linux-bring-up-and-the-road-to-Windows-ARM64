#!/usr/bin/env python3
"""Build only the two external OTG12 modules against the existing mic4 ABI."""
from pathlib import Path
import hashlib
import json
import shutil
import subprocess

root = Path('/mnt/h/matepad-linux')
kernel = Path('/home/whyyds/matepad-linux-kernel')
cache = Path('/home/whyyds/matepad-linux-build-gravity-v1')
out = root / 'out/otg12-runtime'
out.mkdir(parents=True, exist_ok=True)
manifest = {'baseline': 'mic4-otg10; external modules only; no Image/DTB/recovery changes',
            'files': {}}
for name, source in [('mrr_otg_vbus', 'mrr-otg-vbus.c'),
                     ('mrr_pm8150b_charger', 'mrr-pm8150b-charger.c')]:
    work = root / '.scratch/otg12-runtime' / name
    work.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / 'drivers' / source, work / (name + '.c'))
    (work / 'Makefile').write_text('obj-m += ' + name + '.o\n')
    subprocess.run(['make', '-C', str(kernel), 'O=' + str(cache),
                    'ARCH=arm64', 'CROSS_COMPILE=aarch64-linux-gnu-',
                    'M=' + str(work), '-j4', 'modules'], check=True)
    module = work / (name + '.ko')
    vermagic = subprocess.check_output(['modinfo', '-F', 'vermagic', str(module)], text=True).strip()
    if not vermagic.startswith('7.2.0-g9814fb2a88ea-dirty '):
        raise RuntimeError('ABI mismatch: ' + vermagic)
    shutil.copyfile(module, out / module.name)
    manifest['files'][module.name] = {'sha256': hashlib.sha256(module.read_bytes()).hexdigest(),
                                    'vermagic': vermagic,
                                    'source_sha256': hashlib.sha256((root / 'drivers' / source).read_bytes()).hexdigest()}
for name in ['mrr-usb-serial-role.py', 'mrr-usb-serial-role.service']:
    shutil.copyfile(root / 'scripts' / name, out / name)
    manifest['files'][name] = {'sha256': hashlib.sha256((out / name).read_bytes()).hexdigest()}
(out / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
print(out)
