#!/usr/bin/env python3
"""Build v21 GPU diagnostic from byte-identical hardware-tested v18 components.

Run inside WSL. Do not mount Android userdata or start the installed desktop.
"""
from pathlib import Path
import argparse
import hashlib
import shutil
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[1]
base = root / 'out/candidate-v18-menu-keys'
ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('--separate-gpu', action='store_true')
ap.add_argument('--upstream-sqe', action='store_true')
args = ap.parse_args()
if args.upstream_sqe and not args.separate_gpu:
    ap.error('--upstream-sqe requires --separate-gpu')
out = root / ('out/candidate-v23-gpu' if args.upstream_sqe else
              'out/candidate-v22-gpu' if args.separate_gpu else 'out/candidate-v21-gpu')

def run(*args, **kwargs):
    return subprocess.run(list(map(str, args)), check=True, **kwargs)

def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()

out.mkdir(exist_ok=True)
for name in ('Image-mrr-w29', 'boot-uefi-v2.img', 'kernel.config', 'mrr_gt7382.ko',
             'sm8250-huawei-mrr-w29-bringup.dtb'):
    shutil.copyfile(base / name, out / name)
assert digest(out/'boot-uefi-v2.img') == '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
run('aarch64-linux-gnu-gcc', '-static', '-Os', '-s', '-D__user=',
    '-I/usr/aarch64-linux-gnu/include', '-I', root/'linux/include/uapi',
    '-o', out/'mrr-gpu-probe', root/'scripts/gpu-probe.c')
dtb = out / 'sm8250-huawei-mrr-w29-bringup.dtb'
for node in ('/soc@0/gpu@3d00000', '/soc@0/gmu@3d6a000', '/soc@0/gpu@3d00000/zap-shader'):
    run('fdtput', '-t', 's', dtb, node, 'status', 'okay')
run('fdtput', '-t', 's', dtb, '/soc@0/gpu@3d00000/zap-shader', 'firmware-name',
    'qcom/sm8250/huawei/mrr-w29/a650_zap.mdt')
with tempfile.TemporaryDirectory(prefix='mrr-gpu-') as tmp:
    work = Path(tmp)
    with (base/'initramfs.img').open('rb') as f:
        gz = subprocess.Popen(['gzip','-dc'], stdin=f, stdout=subprocess.PIPE)
        run('cpio','-idmu','--quiet',cwd=work,stdin=gz.stdout)
        gz.stdout.close()
        assert gz.wait() == 0
    p = work/'init'
    init = p.read_text()
    needle = '  /bin/mrr-start-persistent\n'
    assert init.count(needle) == 1
    p.write_text(init.replace(needle,
        '  echo "MRR v21 GPU diagnostics: userdata remains unmounted"\n'
        '  /bin/mrr-gpu-diagnostics\n'))
    run(sys.executable, root/'scripts/stage-qcom-firmware.py', work/'lib/firmware',
        root/'out/firmware-source/gpu-stock', '--bundles','a650_zap')
    if args.upstream_sqe:
        upstream = root/'out/firmware-source/linux-firmware'
        sqe = upstream/'a650_sqe.fw'
        assert digest(sqe) == 'c863ceac3a823af215205d7803776bfdc68098c2c2a5d2fd05b4aa77cd336b4b'
        shutil.copyfile(sqe, work/'lib/firmware/qcom/a650_sqe.fw')
        for name in ('LICENSE.qcom', 'NOTICE.qcom'):
            shutil.copyfile(upstream/name, work/'lib/firmware/qcom'/name)
    shutil.copyfile(root/'scripts/gpu-diagnostics.sh', work/'bin/mrr-gpu-diagnostics')
    (work/'bin/mrr-gpu-diagnostics').chmod(0o755)
    shutil.copyfile(out/'mrr-gpu-probe',work/'bin/mrr-gpu-probe')
    (work/'bin/mrr-gpu-probe').chmod(0o755)
    run('sh','-n',work/'init')
    run('bash','-c','set -o pipefail; find . -print0 | sort -z | cpio --null -o --format=newc | gzip -n -9 > "$1"',
        '_',out/'initramfs.img',cwd=work)
env = dict(__import__('os').environ, OUT=str(out))
run('bash', root/'scripts/pack-esp.sh',env=env)
config = (base/'simpleinit.uefi.conf').read_text().replace('Linux Desktop (16 GiB)',
    'Linux GPU diagnostic (userdata unmounted)').replace('boot.timeout = 60','boot.timeout = 10')
if args.separate_gpu:
    config = config.replace('consoleblank=0 panic=0', 'consoleblank=0 msm.separate_gpu_kms=1 panic=0')
(out/'simpleinit.uefi.conf').write_text(config)
run('mcopy','-o','-i',out/'mrr-w29-esp.img',out/'simpleinit.uefi.conf','::/simpleinit.uefi.conf')
run('bash',root/'scripts/verify-payload.sh',env=env)
run(sys.executable,root/'scripts/pack_patch.py',out/'mrr-w29-esp.img',root/'out/preflash-v2/boot.img',
    out/'mrr-w29-patch-v2.img')
files = ['boot-uefi-v2.img','mrr-w29-patch-v2.img','Image-mrr-w29','initramfs.img',dtb.name]
(out/'SHA256SUMS').write_text(''.join(f'{digest(out/n)}  {n}\n' for n in files))
print(f'{out.name}: offline checks passed; GPU authorization/rendering require hardware test.')
