#!/usr/bin/env python3
"""Reproduce normal Kbuild temporary/final banners without changing source."""
from pathlib import Path
import hashlib, json, os, shutil, subprocess

src = Path('/home/whyyds/matepad-linux-kernel')
cache = Path('/home/whyyds/matepad-linux-build-gravity-v1')
audit = Path('/home/whyyds/mrr-smp2p13-audit')
patch = Path('/mnt/h/matepad-linux/patches/smp2p-reset-history-only-on-ssr.patch')
bin_dir = audit/'repro-bin'
bin_dir.mkdir(exist_ok=True)
date = bin_dir/'date'
date.write_text('#!/bin/sh\nif [ "$#" = 0 ]; then printf "%s\\n" "Wed Nov 25 18:28:33 CST 2026"; else exec /usr/bin/date "$@"; fi\n')
date.chmod(0o755)
env = os.environ.copy()
env.pop('KBUILD_BUILD_VERSION', None)
env.pop('KBUILD_BUILD_TIMESTAMP', None)
env.update(PATH=str(bin_dir)+':/usr/bin:/bin:/usr/sbin:/sbin', KBUILD_BUILD_USER='whyyds', KBUILD_BUILD_HOST='DESKTOP-C0LLDDA')
subprocess.run(['git','-C',str(src),'apply','--check','-R',str(patch)],check=True)
subprocess.run(['git','-C',str(src),'apply','-R',str(patch)],check=True)
try:
    (cache/'.version').write_text('28\n')
    subprocess.run(['make','-C',str(src),'O='+str(cache),'ARCH=arm64','CROSS_COMPILE=aarch64-linux-gnu-','-j8','Image'],env=env,check=True)
    for source,name in [('arch/arm64/boot/Image','Image-repro-baseline'),('vmlinux','vmlinux-repro-baseline'),('System.map','System.map-repro-baseline')]:
        shutil.copy2(cache/source,audit/name)
    result={'expected':'358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc','actual':hashlib.sha256((audit/'Image-repro-baseline').read_bytes()).hexdigest()}
    (audit/'repro-result.json').write_text(json.dumps(result,indent=2))
    print(result,flush=True)
finally:
    subprocess.run(['git','-C',str(src),'apply',str(patch)],check=True)
