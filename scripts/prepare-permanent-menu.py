#!/usr/bin/env python3
"""Prepare the persistent UEFI menu ESP and patch image."""
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parent.parent
base = root / 'out/candidate-v18-menu-keys'
out = root / 'out/candidate-v19-permanent-menu'
if out.exists():
    raise SystemExit(f'refusing to overwrite {out}')
out.mkdir()
for name in ('mrr-w29-esp.img', 'Image-mrr-w29', 'sm8250-huawei-mrr-w29-bringup.dtb',
             'initramfs.img', 'kernel.config', 'mrr_gt7382.ko'):
    shutil.copy2(base / name, out / name)
config = (base / 'simpleinit.uefi.conf').read_text()
config = config.replace('boot.current = "mrr-w29"', 'boot.current = "harmonyos-test"')
config = config.replace('boot.default = "mrr-w29"', 'boot.default = "harmonyos-test"')
config = config.replace('boot.timeout = 60', 'boot.timeout = 10')
config = config.replace('HarmonyOS (chainload test)', 'HarmonyOS')
config = config.replace('boot.configs.continue.mode = "none"', 'boot.configs.continue.mode = "exit"')
config = config.replace('boot.configs.simple-init.mode = "none"', 'boot.configs.simple-init.mode = "simple-init"')
(out / 'simpleinit.uefi.conf').write_text(config)
subprocess.run(['mcopy', '-o', '-i', str(out / 'mrr-w29-esp.img'),
                str(out / 'simpleinit.uefi.conf'), '::/simpleinit.uefi.conf'], check=True)
subprocess.run(['python3', str(root / 'scripts/pack_patch.py'),
                str(out / 'mrr-w29-esp.img'), str(root / 'out/preflash-v2/boot.img'),
                str(out / 'mrr-w29-patch-v2.img')], check=True)
print('Prepared permanent-menu ESP: HarmonyOS default, 10 second timeout')
