#!/usr/bin/env python3
"""v18: source keypad, Linux default, corrected Android raw-block URI."""
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parent.parent
base = root/'out/candidate-v16'
out = root/'out/candidate-v18-menu-keys'
out.mkdir(exist_ok=True)
for name in ('mrr-w29-esp.img', 'Image-mrr-w29', 'sm8250-huawei-mrr-w29-bringup.dtb',
             'initramfs.img', 'kernel.config', 'mrr_gt7382.ko'):
    if (out/name).exists():
        raise SystemExit(f'Refusing to overwrite {out/name}')
    shutil.copy2(base/name, out/name)
config = (root/'out/candidate-v17-menu-test/simpleinit.uefi.conf').read_text()
config = config.replace('locate://block@stockboot/', 'locate://block@stockboot')
config = config.replace('boot.current = "harmonyos-test"', 'boot.current = "mrr-w29"')
config = config.replace('boot.default = "harmonyos-test"', 'boot.default = "mrr-w29"')
config = config.replace('boot.timeout = 10', 'boot.timeout = 60')
# Missing mode fields on hidden stock entries produced distracting warnings.
config = config.replace('boot.configs.continue.show = false',
                        'boot.configs.continue.mode = "exit"\nboot.configs.continue.show = false')
config = config.replace('boot.configs.simple-init.show = false',
                        'boot.configs.simple-init.mode = "simple-init"\nboot.configs.simple-init.show = false')
(out/'simpleinit.uefi.conf').write_text(config)
subprocess.run(['mcopy', '-o', '-i', str(out/'mrr-w29-esp.img'),
                str(out/'simpleinit.uefi.conf'), '::/simpleinit.uefi.conf'], check=True)
subprocess.run(['python3', str(root/'scripts/pack_patch.py'), str(out/'mrr-w29-esp.img'),
                str(root/'out/preflash-v2/boot.img'), str(out/'mrr-w29-patch-v2.img')], check=True)
