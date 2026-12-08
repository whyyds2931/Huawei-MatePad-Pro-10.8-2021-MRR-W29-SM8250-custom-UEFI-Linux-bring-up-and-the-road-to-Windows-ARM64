#!/usr/bin/env python3
"""Package charger DT over mic4 plus the isolated initramfs loop-race fix."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess

root=Path('/mnt/h/matepad-linux')
base=Path('/mnt/c/Users/聆语/matepad-mic4')
work=Path('/mnt/c/Users/聆语/matepad-usb7')
name='mic4-usb7-charge2'
dt=work/(name+'.dtb')
assert hashlib.sha256((base/'mic4-reset-retention.dtb').read_bytes()).hexdigest()=='ee1cdfdb172546a6a05afa95d3992bc4662d2097e32ea6c9948a41db6ff32956'
assert hashlib.sha256((base/'Image-mrr-w29').read_bytes()).hexdigest()=='358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc'
shutil.copyfile(base/'mic4-reset-retention.dtb',dt)
node='/soc@0/spmi@c440000/pmic@2/charger@1000'
for prop,val in [('status','okay'),('compatible','huawei,mrr-pm8150b-charger')]:
    subprocess.run(['fdtput','-t','s',str(dt),node,prop,val],check=True)
subprocess.run(['dtc','-q','-I','dtb','-O','dts',str(dt),'-o',str(dt.with_suffix('.dts'))],check=True)
env=os.environ.copy()
env.update(PKG_NAME=name,OUT=str(work/name),KERNEL=str(base/'Image-mrr-w29'),
    DTB=str(dt),RAMDISK=str(work/'initramfs-mic4-loopfix.img'),
    RECOVERY_BASE=str(base/'recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img'),
    VBMETA_BASE=str(base/'recovery_vbmeta-dual-sync6-primary-audio1-sleepfix1-mic4-unlocked.img'))
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
(work/name/'STATUS.txt').write_text('Charger-only DT over mic4 with /init diagnostic-loop ordering correction. Requires the external mrr_pm8150b_charger.ko and rootfs service. Kernel unchanged. USB2 peripheral retained. Build-only status: requires runtime verification. No USB3/OTG/PD claim.\n')
