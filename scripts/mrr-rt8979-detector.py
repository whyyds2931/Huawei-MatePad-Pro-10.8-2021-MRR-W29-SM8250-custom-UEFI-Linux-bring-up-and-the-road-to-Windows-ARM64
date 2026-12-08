#!/usr/bin/env python3
import subprocess,time
psy='/sys/class/power_supply/pm8150b-charger'
while True:
 try:
  s2=int(subprocess.check_output(['i2cget','-y','15','0x25','0x13','b'],stderr=subprocess.DEVNULL),16)
  s1=int(subprocess.check_output(['i2cget','-y','15','0x25','0x12','b'],stderr=subprocess.DEVNULL),16)
  kind=(s2>>4)&7
  limit=0 if (s1&5 or kind==0) else (1500000 if kind in (4,5) else 500000)
  with open(psy+'/current_max','w') as f:f.write(str(limit)+'\n')
  with open('/run/mrr-rt8979-detector.log','a') as f:f.write(f'{time.time():.0f} kind={kind} s1={s1:#x} s2={s2:#x} limit={limit}\n')
 except Exception: pass
 time.sleep(2)
