#!/usr/bin/env python3
"""Build an initial HarmonyOS chainload menu test, retaining stock auto-return.

This is not a permanent dual-boot release: v8 UEFI still restores original boot.
The Android entry reads that restored partition and uses ABL's runtime DT.
"""
from pathlib import Path
import shutil
import subprocess

root = Path(__file__).resolve().parent.parent
base = root/'out/candidate-v16'
out = root/'out/candidate-v17-menu-test'
out.mkdir(exist_ok=False)
for name in ('mrr-w29-esp.img', 'Image-mrr-w29', 'sm8250-huawei-mrr-w29-bringup.dtb',
             'initramfs.img', 'kernel.config', 'mrr_gt7382.ko', 'boot-uefi-v2.img'):
    shutil.copy2(base/name, out/name)
config = subprocess.check_output(['mtype', '-i', str(out/'mrr-w29-esp.img'),
                                  '::/simpleinit.uefi.conf']).decode()
config = config.replace('boot.current = "mrr-w29"', 'boot.current = "harmonyos-test"')
config = config.replace('boot.default = "mrr-w29"', 'boot.default = "harmonyos-test"')
config = config.replace('boot.timeout = 0', 'boot.timeout = 10')
config = config.replace('MRR-W29 Linux bring-up', 'Linux Desktop (16 GiB)')
config += '''
# Diagnostic only: AutoReturnDxe has restored the complete original boot.
locates.stockboot.by_gpt_name = "boot"
locates.stockboot.by_disk_label = "gpt"
boot.configs.harmonyos-test.mode = "linux"
boot.configs.harmonyos-test.desc = "HarmonyOS (chainload test)"
boot.configs.harmonyos-test.show = true
boot.configs.harmonyos-test.enabled = true
boot.configs.harmonyos-test.extra.abootimg = "locate://block@stockboot/"
boot.configs.harmonyos-test.extra.use_uefi = false
boot.configs.harmonyos-test.extra.load_custom_address = false
boot.configs.harmonyos-test.extra.pass_kernel_fdt_as_dtb = true
boot.configs.harmonyos-test.extra.skip_abootimg_cmdline = true
boot.configs.harmonyos-test.extra.skip_dtb_after_kernel = true
boot.configs.harmonyos-test.extra.skip_dtbo = true
boot.configs.harmonyos-test.extra.update_splash = false
boot.configs.harmonyos-test.extra.add_uefi_runtime = false
boot.configs.continue.show = false
boot.configs.simple-init.show = false
boot.uefi_bootmenu = false
'''
(out/'simpleinit.uefi.conf').write_text(config)
subprocess.run(['mcopy', '-o', '-i', str(out/'mrr-w29-esp.img'),
                str(out/'simpleinit.uefi.conf'), '::/simpleinit.uefi.conf'], check=True)
subprocess.run(['python3', str(root/'scripts/pack_patch.py'), str(out/'mrr-w29-esp.img'),
                str(root/'out/preflash-v2/boot.img'), str(out/'mrr-w29-patch-v2.img')], check=True)
print('Menu test prepared; stock auto-return remains enabled')
