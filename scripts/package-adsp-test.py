#!/usr/bin/env python3
"""WSL: v28 changes only the DTB of the hardware-tested v27 payload."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess

repo = Path(__file__).resolve().parents[1]
base = repo / 'out/candidate-v27-radios'
out = repo / 'out/candidate-v28-adsp'
src = Path('/home/whyyds/matepad-linux-kernel')
build = Path('/home/whyyds/mrr-build-v24')

def run(*args, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, **kwargs)

out.mkdir(exist_ok=True)
for name in ('sm8250-huawei-mrr-w29-radios.dts', 'sm8250-huawei-mrr-w29-adsp.dts'):
    shutil.copyfile(repo/'dts'/name, src/'arch/arm64/boot/dts/qcom'/name)
run('make', '-C', src, f'O={build}', 'ARCH=arm64', 'CROSS_COMPILE=aarch64-linux-gnu-',
    'qcom/sm8250-huawei-mrr-w29-adsp.dtb')
dtb = out/'sm8250-huawei-mrr-w29-bringup.dtb'
shutil.copyfile(build/'arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-adsp.dtb', dtb)
for node, value in [('slpi@88c00000', '0 88c00000 0 1500000'),
                    ('adsp@8a100000', '0 8a100000 0 1d00000'),
                    ('spss@8be00000', '0 8be00000 0 100000')]:
    result = run('fdtget', '-t', 'x', dtb, '/reserved-memory/'+node, 'reg', capture_output=True, text=True)
    assert result.stdout.strip() == value, (node, result.stdout)
manifest = json.loads((repo/'out/radio-audio/firmware/qcom/sm8250/huawei/mrr-w29/STAGED-adsp.json').read_text())
segments = [s for s in manifest['bundles'][0]['segments'] if s['loadable']]
assert all(int(s['flags'], 16) & 0x8000000 for s in segments), 'Firmware must be relocatable'
assert max(s['physical_address']+s['memory_size'] for s in segments) - min(s['physical_address'] for s in segments) == 0x1d00000
for name in ('Image-mrr-w29', 'initramfs.img', 'boot-uefi-v2.img', 'kernel.config', 'adsp-firmware.tar.gz', 'mrr_gt7382.ko'):
    shutil.copyfile(base/name, out/name)
cfg = (base/'simpleinit.uefi.conf').read_text().replace('Linux radios / ADSP diagnostic', 'Linux radios / ADSP memory fix')
(out/'simpleinit.uefi.conf').write_text(cfg)
env = dict(os.environ, OUT=str(out))
run('bash', repo/'scripts/pack-esp.sh', env=env)
run('mcopy', '-o', '-i', out/'mrr-w29-esp.img', out/'simpleinit.uefi.conf', '::/simpleinit.uefi.conf')
run('bash', repo/'scripts/verify-payload.sh', env=env)
run('python3', repo/'scripts/pack_patch.py', out/'mrr-w29-esp.img', repo/'out/preflash-v2/boot.img', out/'mrr-w29-patch-v2.img')
names = ['boot-uefi-v2.img', 'mrr-w29-patch-v2.img', 'Image-mrr-w29', 'initramfs.img', dtb.name]
(out/'SHA256SUMS').write_text(''.join(hashlib.sha256((out/n).read_bytes()).hexdigest()+'  '+n+'\n' for n in names))
print((out/'SHA256SUMS').read_text())
