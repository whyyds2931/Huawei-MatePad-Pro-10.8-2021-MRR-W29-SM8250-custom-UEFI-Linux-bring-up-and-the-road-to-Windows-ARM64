#!/usr/bin/env python3
"""Enable only board charging buses, retaining mic4 kernel and USB2 path."""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess

root=Path('/mnt/h/matepad-linux')
base=Path('/mnt/c/Users/聆语/matepad-usb7/mic4-usb7-charge2')
work=Path('/mnt/c/Users/聆语/matepad-usb8')
name='mic4-usb8-i2c'
work.mkdir(exist_ok=True)
dt=work/(name+'.dtb')
source=base/'mic4-usb7-charge2.dtb'
assert hashlib.sha256(source.read_bytes()).hexdigest()=='c5ccafc07fa3b0022ae9ca90d7012b1682d74c01daf75c051e51fb0c3762f89e'
shutil.copyfile(source,dt)
def put(node,prop,*values,kind='s'):
    subprocess.run(['fdtput','-t',kind,str(dt),node,prop,*values],check=True)
def delete(node,prop):
    if subprocess.run(['fdtget',str(dt),node,prop],capture_output=True).returncode==0:
        subprocess.run(['fdtput','-d',str(dt),node,prop],check=True)

for node in ['/soc@0/geniqup@9c0000/i2c@984000',
             '/soc@0/geniqup@8c0000/i2c@884000']:
    put(node,'status','okay')
    # Match the existing working FIFO I2C adapters; do not bind the full
    # reference-board ICC/GPI module stack just to read these board chips.
    for prop in ['interconnects','interconnect-names','dmas','dma-names']:
        delete(node,prop)
    put(node,'clock-frequency','186a0',kind='x')  # 100 kHz for board ID probes
put('/soc@0/geniqup@8c0000/i2c@884000/typec-mux@42','status','disabled')
subprocess.run(['dtc','-q','-I','dtb','-O','dts',str(dt),'-o',str(dt.with_suffix('.dts'))],check=True)
env=os.environ.copy()
env.update(PKG_NAME=name,OUT=str(work/name),KERNEL=str(base/'Image-mrr-w29'),
    DTB=str(dt),RAMDISK=str(base/'initramfs-mic4-loopfix.img'),
    RECOVERY_BASE=str(base/'recovery-mic4-usb7-charge2.img'),
    VBMETA_BASE=str(base/'recovery_vbmeta-mic4-usb7-charge2-unlocked.img'))
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
(work/name/'STATUS.txt').write_text('UNVERIFIED board I2C ID probe. USB2 peripheral retained. No role/power switching. Kernel and ramdisk unchanged from usb7-charge2.\n')
