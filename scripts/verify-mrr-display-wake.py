#!/usr/bin/env python3
"""Device-root DPMS/backlight and evdev-injected wake regression.

Injected events test the software path, not PMIC/touch hardware wake from
system suspend. This script never requests system suspend.
"""
import os
import pwd
import struct
import subprocess
import time
from pathlib import Path

uid = pwd.getpwnam('mrr').pw_uid
prefix = ['runuser','-u','mrr','--','env','QT_QPA_PLATFORM=wayland',
          'WAYLAND_DISPLAY=wayland-1',f'XDG_RUNTIME_DIR=/run/user/{uid}',
          f'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus']
bl = Path('/sys/class/backlight/mrr_rt8555_diag')
dpms = next(Path('/sys/class/drm').glob('card*-DSI-*/dpms'))

def display(state):
    subprocess.run(prefix+['kscreen-doctor','--dpms',state],check=True,
                   timeout=6,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE)

def emit(device, items):
    with open(device,'wb',buffering=0) as f:
        f.write(b''.join(struct.pack('llHHi',0,0,*e) for e in items+[(0,0,0)]))

def key():
    emit('/dev/input/event0',[(1,116,1)])
    time.sleep(.1)
    emit('/dev/input/event0',[(1,116,0)])

def double_tap():
    for track in (4001,4002):
        emit('/dev/input/event3',[(3,47,0),(3,57,track),(3,53,800),(3,54,1200),(3,48,20),(1,330,1)])
        time.sleep(.08)
        emit('/dev/input/event3',[(3,47,0),(3,57,-1),(1,330,0)])
        time.sleep(.12)

def check(on):
    time.sleep(.7)
    mode=dpms.read_text().strip()
    power=int((bl/'bl_power').read_text())
    actual=int((bl/'actual_brightness').read_text())
    print('state',mode,'bl_power',power,'actual',actual,flush=True)
    assert mode == ('On' if on else 'Off')
    assert power == (0 if on else 4)
    assert (actual > 0) if on else (actual == 0)

try:
    for i in range(6):
        display('on'); check(True)
        key(); check(False)
        time.sleep(1)
        if i%2:
            key()
        else:
            double_tap()
        check(True)
        print('PASS',i+1,'key-wake' if i%2 else 'double-tap-wake',flush=True)
finally:
    display('on')
