#!/usr/bin/env python3
"""Install validated external modules for next boot; never unbind live Type-C."""
from pathlib import Path
import datetime
import hashlib
import json
import os
import shutil
import subprocess

base = Path(__file__).resolve().parent
manifest = json.loads((base / 'manifest.json').read_text())
if not Path('/proc/device-tree/chosen/mrr,otg10').exists():
    raise SystemExit('Requires the mic4-otg10 device tree')
for name, entry in manifest['files'].items():
    if hashlib.sha256((base / name).read_bytes()).hexdigest() != entry['sha256']:
        raise SystemExit('Hash mismatch: ' + name)
for name in ['mrr_otg_vbus.ko', 'mrr_pm8150b_charger.ko']:
    magic = subprocess.check_output(['modinfo', '-F', 'vermagic', str(base / name)], text=True)
    if magic.split()[0] != os.uname().release:
        raise SystemExit('Kernel ABI mismatch: ' + name)
backup = Path('/var/lib/mrr-otg12') / ('backup-' + datetime.datetime.now().strftime('%Y%m%d-%H%M%S'))
backup.mkdir(parents=True, exist_ok=False)
targets = {
    'mrr_otg_vbus.ko': Path('/var/lib/mrr-otg10/mrr-otg-vbus.ko'),
    'mrr_pm8150b_charger.ko': Path('/var/lib/mrr-usb7/mrr_pm8150b_charger.ko'),
    'mrr-usb-serial-role.py': Path('/usr/local/sbin/mrr-usb-serial-role'),
    'mrr-usb-serial-role.service': Path('/etc/systemd/system/mrr-usb-serial-role.service'),
}
for name, target in targets.items():
    if target.exists():
        shutil.copy2(target, backup / name)
    staged = target.with_name(target.name + '.new')
    shutil.copyfile(base / name, staged)
    staged.chmod(0o755 if name.endswith('.py') else 0o644)
    staged.replace(target)
dropin = Path('/etc/systemd/system/mrr-otg10.service.d/20-otg12-order.conf')
dropin.parent.mkdir(parents=True, exist_ok=True)
if dropin.exists():
    shutil.copy2(dropin, backup / dropin.name)
dropin.write_text('[Unit]\nRequires=mrr-charger.service mrr-usb-serial-role.service\n'
                  'After=mrr-charger.service mrr-usb-serial-role.service\n')
shutil.copyfile(base / 'manifest.json', Path('/var/lib/mrr-otg12/manifest.json'))
subprocess.run(['systemctl', 'daemon-reload'], check=True)
subprocess.run(['systemctl', 'enable', 'mrr-usb-serial-role.service'], check=True)
print('Installed for recovery reboot; backup:', backup)
