#!/usr/bin/env python3
"""WSL: package the v27 radio probe, retaining the tested boot layout."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

repo = Path(__file__).resolve().parents[1]
out = repo / 'out/candidate-v27-radios'
base = repo / 'out/candidate-v25-gpu-wc'
src = Path('/home/whyyds/matepad-linux-kernel')
build = Path('/home/whyyds/mrr-build-v24')
firmware = repo / 'out/radio-audio/firmware'

def run(*a, **kw):
    subprocess.run(list(map(str, a)), check=True, **kw)

# Rebuild the DTB after any final firmware-name correction.
shutil.copyfile(repo/'dts/sm8250-huawei-mrr-w29-radios.dts', src/'arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-radios.dts')
run('make', '-C', src, f'O={build}', 'ARCH=arm64', 'CROSS_COMPILE=aarch64-linux-gnu-', 'qcom/sm8250-huawei-mrr-w29-radios.dtb')
shutil.copyfile(build/'arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-radios.dtb', out/'sm8250-huawei-mrr-w29-bringup.dtb')
with tempfile.TemporaryDirectory(prefix='mrr-v27-') as tmp:
    root = Path(tmp)
    run('bash', '-c', 'set -o pipefail; gzip -dc "$1" | cpio -idmu --quiet', '_', base/'initramfs.img', cwd=root)
    # Rebuild board modules with the new config, using its built-in exports.
    shutil.copyfile(build/'vmlinux.symvers', build/'Module.symvers')
    for directory, module in [('mrr-gt7382','mrr_gt7382'), ('mrr-rt8555','mrr_rt8555'),
                              ('mrr-backlight-bus','mrr_backlight_bus')]:
        mod = root/directory
        shutil.copytree(repo/'drivers'/directory, mod)
        run('make', '-C', src, f'O={build}', 'ARCH=arm64',
            'CROSS_COMPILE=aarch64-linux-gnu-', f'M={mod}', 'modules')
        shutil.copyfile(mod/(module+'.ko'), root/'lib/modules'/(module+'.ko'))
        shutil.rmtree(mod)
    for name in ('ath11k', 'qca', 'LICENSES'):
        shutil.copytree(firmware/name, root/'lib/firmware'/name, dirs_exist_ok=True)
    shutil.copyfile(firmware/'WHENCE', root/'lib/firmware/WHENCE-radios')
    for name in ('regulatory.db', 'regulatory.db.p7s'):
        shutil.copyfile(Path('/home/whyyds/mrr-gpu-userspace/lib/firmware')/name, root/'lib/firmware'/name)
    # ADSP is intentionally staged via USB into RAM after first radio boot:
    # the 64 MiB ESP cannot hold its bundle alongside the uncompressed Image.
    run('bash', '-c', 'set -o pipefail; find . -print0 | sort -z | cpio --null -o --format=newc --quiet | gzip -n -9 > "$1"', '_', out/'initramfs.img', cwd=root)
    shutil.copyfile(root/'lib/modules/mrr_gt7382.ko', out/'mrr_gt7382.ko')
shutil.copyfile(base/'boot-uefi-v2.img', out/'boot-uefi-v2.img')
cfg = (base/'simpleinit.uefi.conf').read_text().replace('Linux GPU diagnostic (userdata unmounted)', 'Linux radios / ADSP diagnostic')
(out/'simpleinit.uefi.conf').write_text(cfg)
env = dict(os.environ, OUT=str(out))
run('bash', repo/'scripts/pack-esp.sh', env=env)
run('mcopy', '-o', '-i', out/'mrr-w29-esp.img', out/'simpleinit.uefi.conf', '::/simpleinit.uefi.conf')
run('bash', repo/'scripts/verify-payload.sh', env=env)
run('python3', repo/'scripts/pack_patch.py', out/'mrr-w29-esp.img', repo/'out/preflash-v2/boot.img', out/'mrr-w29-patch-v2.img')
names = ['boot-uefi-v2.img','mrr-w29-patch-v2.img','Image-mrr-w29','initramfs.img','sm8250-huawei-mrr-w29-bringup.dtb']
(out/'SHA256SUMS').write_text(''.join(hashlib.sha256((out/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in names))
run('tar', '-czf', out/'adsp-firmware.tar.gz', '-C', firmware, 'qcom/sm8250/huawei/mrr-w29')
print((out/'SHA256SUMS').read_text())
