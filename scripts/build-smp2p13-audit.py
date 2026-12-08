#!/usr/bin/env python3
"""Audit the existing incremental cache against mic4 before building SMP2P13."""
from pathlib import Path
import gzip, hashlib, json, os, shutil, subprocess

root = Path('/mnt/h/matepad-linux')
src = Path('/home/whyyds/matepad-linux-kernel')
cache = Path('/home/whyyds/matepad-linux-build-gravity-v1')
audit = Path('/home/whyyds/mrr-smp2p13-audit')
audit.mkdir(exist_ok=False)
baseline = Path('/mnt/c/Users/聆语/matepad-otg10/mic4-otg10/Image-mrr-w29')
def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def run(args, **kwargs): return subprocess.run(args, check=True, **kwargs)
def config(text): return dict(line.split('=', 1) for line in text.splitlines() if line.startswith('CONFIG_') and '=' in line)
running = config(gzip.decompress((root/'.scratch/otg12-running-config.gz').read_bytes()).decode())
building = config((cache/'.config').read_text())
changes = {k: [running.get(k), building.get(k)] for k in running.keys() | building.keys() if running.get(k) != building.get(k)}
(audit/'config-diff.json').write_text(json.dumps(changes, indent=2))
if changes: raise RuntimeError('Config differs from running mic4; inspect config-diff.json')
assert digest(baseline) == '358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc'
(audit/'source-before.diff').write_bytes(subprocess.check_output(['git','-C',str(src),'diff']))
shutil.copy2(cache/'.config', audit/'config')
shutil.copy2(cache/'arch/arm64/boot/Image', audit/'Image-cache-before')
shutil.copy2(cache/'vmlinux', audit/'vmlinux-cache-before')
for rel in ['drivers/remoteproc/qcom_q6v5.c','drivers/remoteproc/qcom_q6v5.h','drivers/soc/qcom/smp2p.c']:
    target = audit/rel
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src/rel, target)
old = root/'patches/q6v5-slpi-stale-handover.patch'
fix = root/'patches/smp2p-reset-history-only-on-ssr.patch'
run(['git','-C',str(src),'apply','--check','-R',str(old)])
run(['git','-C',str(src),'apply','-R',str(old)])
run(['git','-C',str(src),'apply','--check','-R',str(fix)])
run(['git','-C',str(src),'apply','-R',str(fix)])
env = os.environ.copy()
env.update(KBUILD_BUILD_VERSION='29', KBUILD_BUILD_TIMESTAMP='Wed Nov 25 18:28:33 CST 2026',
           KBUILD_BUILD_USER='whyyds', KBUILD_BUILD_HOST='DESKTOP-C0LLDDA')
try:
    run(['make','-C',str(src),'O='+str(cache),'ARCH=arm64','CROSS_COMPILE=aarch64-linux-gnu-', '-j8','Image'], env=env)
    shutil.copy2(cache/'arch/arm64/boot/Image', audit/'Image-rebuilt-baseline')
    shutil.copy2(cache/'vmlinux', audit/'vmlinux-rebuilt-baseline')
    shutil.copy2(cache/'System.map', audit/'System.map-rebuilt-baseline')
    result = {'expected': digest(baseline), 'rebuilt': digest(audit/'Image-rebuilt-baseline')}
    (audit/'baseline-result.json').write_text(json.dumps(result, indent=2))
    print(json.dumps(result), flush=True)
finally:
    run(['git','-C',str(src),'apply',str(fix)])
