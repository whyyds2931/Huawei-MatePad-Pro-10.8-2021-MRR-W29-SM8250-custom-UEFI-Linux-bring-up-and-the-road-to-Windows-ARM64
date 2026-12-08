#!/usr/bin/env python3
"""Board-correct OTG supply + TCPM, fixed 5V PDOs for first role tests."""
from pathlib import Path
import hashlib, os, shutil, subprocess
root=Path('/mnt/h/matepad-linux')
base=Path('/mnt/c/Users/聆语/matepad-usb9/mic4-usb9-mmio')
work=Path('/mnt/c/Users/聆语/matepad-otg10')
name='mic4-otg10'
work.mkdir(exist_ok=True)
dt=work/(name+'.dtb')
source=base/'mic4-usb9-mmio.dtb'
assert hashlib.sha256(source.read_bytes()).hexdigest()=='496b368563b1989ffe3ac78e453985692d3662813072bc114a0feb0a5dd2df84'
shutil.copyfile(source,dt)
def put(n,p,*v,kind='s'):
    subprocess.run(['fdtput','-t',kind,str(dt),n,p,*v],check=True)
def create(n): subprocess.run(['fdtput','-c',str(dt),n],check=True)
def delete(n,p):
    if subprocess.run(['fdtget',str(dt),n,p],capture_output=True).returncode==0:
        subprocess.run(['fdtput','-d',str(dt),n,p],check=True)
def ph(n): return subprocess.check_output(['fdtget','-t','x',str(dt),n,'phandle'],text=True).strip()
tlmm='/soc@0/pinctrl@f100000'
gp=ph(tlmm)
# Fresh handles are above the inherited maximum of 0x10a.
ocp=tlmm+'/mrr-otg-ocp-state'
create(ocp)
put(ocp,'phandle','200',kind='x')
put(ocp,'pins','gpio114')
put(ocp,'function','gpio')
put(ocp,'drive-strength','2',kind='x')
put(ocp,'bias-pull-up')
put(ocp,'input-enable')
reg='/soc@0/geniqup@9c0000/i2c@984000/otg-vbus@75'
create(reg)
put(reg,'compatible','huawei,mrr-rt6160-otg')
put(reg,'reg','75',kind='x')
put(reg,'phandle','201',kind='x')
put(reg,'regulator-name','mrr-otg-vbus')
put(reg,'regulator-min-microvolt',format(5200000,'x'),kind='x')
put(reg,'regulator-max-microvolt',format(5200000,'x'),kind='x')
put(reg,'enable-gpios',gp,'a2','0',kind='x')
put(reg,'output-gpios',gp,'64','0',kind='x')
put(reg,'cutoff-gpios',gp,'5b','0',kind='x')
put(reg,'ocp-gpios',gp,'72','1',kind='x')
put(reg,'pinctrl-names','default')
put(reg,'pinctrl-0','200',kind='x')
adc=ph('/soc@0/spmi@c440000/pmic@2/adc@3100')
put(reg,'io-channels',adc,'8',kind='x')
put(reg,'io-channel-names','vbus')
pmic='/soc@0/spmi@c440000/pmic@2'
put(pmic+'/usb-vbus-regulator@1100','status','disabled')
typec=pmic+'/typec@1500'
put(typec,'status','okay')
put(typec,'vdd-vbus-supply','201',kind='x')
con=typec+'/connector'
put(con,'vbus-supply','201',kind='x')
put(con,'power-role','dual')
put(con,'data-role','dual')
put(con,'try-power-role','sink')
put(con,'op-sink-microwatt',format(2500000,'x'),kind='x')
put(con,'source-pdos','26019032',kind='x') # 5 V 500 mA, dual role/data swap
put(con,'sink-pdos','26019096',kind='x')   # 5 V 1500 mA initially
# Do not advertise unsupported DP or route SBU through a nonexistent FSA4480.
subprocess.run(['fdtput','-r',str(dt),con+'/altmodes'],check=True)
for n in [con+'/ports/port@1/endpoint',con+'/ports/port@2/endpoint']:
    delete(n,'remote-endpoint')
dwc='/soc@0/usb@a6f8800/usb@a600000'
put(dwc,'dr_mode','otg')
put(dwc,'usb-role-switch')
put(dwc,'role-switch-default-mode','peripheral')
usb_ep=dwc+'/ports/port@0/endpoint'
con_ep=con+'/ports/port@0/endpoint'
put(usb_ep,'phandle','202',kind='x')
put(con_ep,'phandle','203',kind='x')
put(usb_ep,'remote-endpoint','203',kind='x')
put(con_ep,'remote-endpoint','202',kind='x')
put('/chosen','mrr,otg10','rt6160-protected-tcpm-5v')
subprocess.run(['dtc','-q','-I','dtb','-O','dts',str(dt),'-o',str(dt.with_suffix('.dts'))],check=True)
env=os.environ.copy()
env.update(PKG_NAME=name,OUT=str(work/name),KERNEL=str(base/'Image-mrr-w29'),
 DTB=str(dt),RAMDISK=str(base/'initramfs-mic4-loopfix.img'),
 RECOVERY_BASE=str(base/'recovery-mic4-usb9-mmio.img'),
 VBMETA_BASE=str(base/'recovery_vbmeta-mic4-usb9-mmio-unlocked.img'))
subprocess.run(['bash',str(root/'scripts/package-arch-flash.sh')],env=env,check=True)
(work/name/'STATUS.txt').write_text('UNVERIFIED OTG 5V candidate. Requires mrr-otg10.service. Original mic4 kernel; protected external RT6160, no PMIC internal boost. Fixed QMP normal orientation retained. No fast charge yet.\n')
