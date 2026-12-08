#!/usr/bin/env python3
"""Enable QMP with the SM8250 vendor DWC31 register window; retain mic4 Image."""
from pathlib import Path
import hashlib, os, shutil, subprocess

root = Path('/mnt/h/matepad-linux')
base = Path('/mnt/c/Users/聆语/matepad-usb8/mic4-usb8-i2c')
work = Path('/mnt/c/Users/聆语/matepad-usb9')
name = 'mic4-usb9-mmio'
work.mkdir(exist_ok=True)
dt = work / (name + '.dtb')
src = base / 'mic4-usb8-i2c.dtb'
assert hashlib.sha256(src.read_bytes()).hexdigest() == 'c0c0d8ba8688c1d6a2e20ff8cf66b2935d588dc54c10be8c41634fcecb73af53'
assert hashlib.sha256((base / 'Image-mrr-w29').read_bytes()).hexdigest() == '358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc'
shutil.copyfile(src, dt)
def put(n, p, *v, kind='s'):
    subprocess.run(['fdtput', '-t', kind, str(dt), n, p, *v], check=True)
def delete(n,p):
    if subprocess.run(['fdtget',str(dt),n,p], capture_output=True).returncode == 0:
        subprocess.run(['fdtput','-d',str(dt),n,p],check=True)
qmp = '/soc@0/phy@88e8000'
wrapper = '/soc@0/usb@a6f8800'
dwc = wrapper + '/usb@a600000'
put(qmp, 'status', 'okay')
delete(qmp, 'orientation-switch')
put(qmp+'/ports/port@1/endpoint', 'data-lanes', '1','0',kind='x')
port = qmp+'/ports/port@0'
put(port,'#address-cells','1',kind='x')
put(port,'#size-cells','0',kind='x')
put(port+'/endpoint','reg','0',kind='x')
subprocess.run(['fdtput','-c',str(dt),port+'/endpoint@1'],check=True)
put(port+'/endpoint@1','reg','1',kind='x')
put(port+'/endpoint@1','data-lanes','1','0',kind='x')
for n in [qmp+'/ports/port@0/endpoint', qmp+'/ports/port@2/endpoint']:
    delete(n,'remote-endpoint')
delete(wrapper,'qcom,select-utmi-as-pipe-clk')
put(dwc,'maximum-speed','super-speed')
# Vendor kona-usb.dtsi maps 0xd93c bytes. LLUCTL(0)=0xd024, outside
# inherited 0xcd00; explicit Gen1 accesses it on our verified DWC31 IP.
put(dwc,'reg','0','a600000','0','d93c',kind='x')
hs = subprocess.check_output(['fdtget','-t','x',str(dt),'/soc@0/phy@88e3000','phandle'],text=True).strip()
ss = subprocess.check_output(['fdtget','-t','x',str(dt),qmp,'phandle'],text=True).strip()
put(dwc,'phys',hs,ss,'0',kind='x')
put(dwc,'phy-names','usb2-phy','usb3-phy')
put('/chosen','mrr,usb9-phy','mmio-d93c-gen1')
subprocess.run(['dtc','-q','-I','dtb','-O','dts',str(dt),'-o',str(dt.with_suffix('.dts'))],check=True)
env=os.environ.copy()
env.update(PKG_NAME=name,OUT=str(work/name),KERNEL=str(base/'Image-mrr-w29'),
 DTB=str(dt),RAMDISK=str(base/'initramfs-mic4-loopfix.img'),
 RECOVERY_BASE=str(base/'recovery-mic4-usb8-i2c.img'),
 VBMETA_BASE=str(base/'recovery_vbmeta-mic4-usb8-i2c-unlocked.img'))
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
(work/name/'STATUS.txt').write_text('UNVERIFIED until runtime tests. mic4 kernel, USB8 I2C, vendor DWC31 MMIO range, Gen1 QMP peripheral with fixed normal orientation. Needs mrr-usb9-phy.service. OTG not enabled.\n')
