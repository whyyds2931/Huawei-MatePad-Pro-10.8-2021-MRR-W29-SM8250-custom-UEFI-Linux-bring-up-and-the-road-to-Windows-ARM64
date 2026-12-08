#!/usr/bin/env python3
"""WSL: derive staged USB-only DT candidates from the verified mic4 package."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess

p = argparse.ArgumentParser()
p.add_argument('stage', choices=['phy-probe', 'superspeed', 'native-speed'])
a = p.parse_args()
root = Path('/mnt/h/matepad-linux')
base = Path('/mnt/c/Users/聆语/matepad-mic4')
work = Path('/mnt/c/Users/聆语/matepad-usb6')
name = 'mic4-usb6-' + a.stage
dt = work / (name + '.dtb')
assert hashlib.sha256((base/'mic4-reset-retention.dtb').read_bytes()).hexdigest() == 'ee1cdfdb172546a6a05afa95d3992bc4662d2097e32ea6c9948a41db6ff32956'
assert hashlib.sha256((base/'Image-mrr-w29').read_bytes()).hexdigest() == '358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc'
shutil.copy2(base/'mic4-reset-retention.dtb', dt)
def put(node, prop, *values, kind='s'):
    subprocess.run(['fdtput','-t',kind,str(dt),node,prop,*values],check=True)
def delete(node, prop):
    exists=subprocess.run(['fdtget',str(dt),node,prop],capture_output=True).returncode == 0
    if exists: subprocess.run(['fdtput','-d',str(dt),node,prop],check=True)
qmp='/soc@0/phy@88e8000'
wrapper='/soc@0/usb@a6f8800'
dwc=wrapper+'/usb@a600000'
put(qmp,'status','okay')
delete(qmp,'orientation-switch')
put(qmp+'/ports/port@1/endpoint','data-lanes','1','0',kind='x')
if a.stage != 'phy-probe':
    port=qmp+'/ports/port@0'
    put(port,'#address-cells','1',kind='x')
    put(port,'#size-cells','0',kind='x')
    put(port+'/endpoint','reg','0',kind='x')
    ep=port+'/endpoint@1'
    subprocess.run(['fdtput','-c',str(dt),ep],check=True)
    put(ep,'reg','1',kind='x')
    put(ep,'data-lanes','1','0',kind='x')
for n in [qmp+'/ports/port@0/endpoint',qmp+'/ports/port@2/endpoint']:
    delete(n,'remote-endpoint')
if a.stage != 'phy-probe':
    delete(wrapper,'qcom,select-utmi-as-pipe-clk')
    # Explicit Gen1 limit triggers LLUCTL @ 0xd024 beyond the inherited
    # SM8250 0xcd00 MMIO range. Native Gen2 negotiation avoids that path.
    put(dwc,'maximum-speed','super-speed' if a.stage == 'superspeed' else 'super-speed-plus-gen2x1')
    hs=subprocess.check_output(['fdtget','-t','x',str(dt),'/soc@0/phy@88e3000','phandle'],text=True).strip()
    ss=subprocess.check_output(['fdtget','-t','x',str(dt),qmp,'phandle'],text=True).strip()
    # QMP_USB43DP_USB3_PHY is 0, not the generic PHY_TYPE_USB3 value.
    put(dwc,'phys',hs,ss,'0',kind='x')
    put(dwc,'phy-names','usb2-phy','usb3-phy')
subprocess.run(['dtc','-q','-I','dtb','-O','dts',str(dt),'-o',str(dt.with_suffix('.dts'))],check=True)
env=os.environ.copy()
env.update(PKG_NAME=name,OUT=str(work/name),KERNEL=str(base/'Image-mrr-w29'),
    DTB=str(dt),RAMDISK=str(base/'initramfs-dual-sync6-primary-audio1-sleepfix1.img'),
    RECOVERY_BASE=str(base/'recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img'),
    VBMETA_BASE=str(base/'recovery_vbmeta-dual-sync6-primary-audio1-sleepfix1-mic4-unlocked.img'))
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
(work/name/'STATUS.txt').write_text(
    f'UNVERIFIED USB candidate {name}. Kernel/ramdisk/first 32MiB unchanged from mic4.\n'
    'Only QMP/USB DT properties changed. OTG and charger remain unchanged.\n'
    'Requires manual loading of aux-bridge.ko then phy-qcom-qmp-combo.ko over Wi-Fi SSH.\n'
    'phy-probe preserves USB2 UTMI; superspeed switches DWC3 to the QMP PHY.\n'
    'Static normal orientation only. Roll back to verified matepad-mic4.\n')
