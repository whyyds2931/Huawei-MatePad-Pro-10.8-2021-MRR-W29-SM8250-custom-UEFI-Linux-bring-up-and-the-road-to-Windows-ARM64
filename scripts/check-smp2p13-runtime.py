#!/usr/bin/env python3
"""Read IRQ deltas without stopping processors or masking interrupts."""
from pathlib import Path
import json, subprocess, time

def snapshot():
    result={}
    for line in Path('/proc/interrupts').read_text().splitlines():
        if 'smp2p-slpi' not in line: continue
        parts=line.split()
        idx=1
        counts=[]
        while idx<len(parts) and parts[idx].isdigit():
            counts.append(int(parts[idx])); idx+=1
        label=' '.join(parts[idx:])
        result[label]=sum(counts)
    return result

before=snapshot()
time.sleep(12)
after=snapshot()
delta={k:after[k]-v for k,v in before.items()}
print(json.dumps({'before':before,'after':after,'delta':delta},indent=2),flush=True)
assert any('ipcc' in k and v>0 for k,v in delta.items()), 'No ordinary SLPI notifications observed'
for key,value in delta.items():
    if 'q6v5' in key: assert value==0,(key,value)
for rp in Path('/sys/class/remoteproc').glob('remoteproc*'):
    print(rp.name,(rp/'name').read_text().strip(),(rp/'state').read_text().strip(),flush=True)
    assert (rp/'state').read_text().strip()=='running'
print('PASS: ordinary notifications continue without duplicate ready/handover IRQs.',flush=True)
subprocess.run(['systemctl','--failed','--no-pager'],check=True)
