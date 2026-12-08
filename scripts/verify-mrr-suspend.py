#!/usr/bin/env python3
"""Root-only bounded s2idle regression using the verified PMIC RTC alarm.

No systemd masks or idle policy are changed. Run detached: USB serial
disconnects and its getty may restart across a successful suspend/resume.
"""
import argparse
import math
import struct
import subprocess
import time
import wave
from pathlib import Path

p=argparse.ArgumentParser()
p.add_argument('--seconds',type=int,nargs='+',default=[5,10,20])
a=p.parse_args()
assert all(3 <= n <= 120 for n in a.seconds)
u=['runuser','-u','mrr','--','env','XDG_RUNTIME_DIR=/run/user/1001',
   'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus',
   'QT_QPA_PLATFORM=wayland','WAYLAND_DISPLAY=wayland-1']
def run(argv):
    return subprocess.run(argv,check=True,timeout=15,capture_output=True,text=True).stdout.strip()
def display(mode):
    run(u+['kscreen-doctor','--dpms',mode]);time.sleep(1)
def state(on):
    mode=Path('/sys/class/drm/card1-DSI-1/dpms').read_text().strip()
    actual=int(Path('/sys/class/backlight/mrr_rt8555_diag/actual_brightness').read_text())
    assert mode == ('On' if on else 'Off'),mode
    assert actual>0 if on else actual==0,(on,actual)
    print('DISPLAY',mode,actual,flush=True)

boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip()
print('BOOT',boot,flush=True)
with wave.open('/run/mrr-suspend-tone.wav','wb') as f:
    f.setparams((2,2,48000,0,'NONE','not compressed'))
    f.writeframes(b''.join(struct.pack('<hh',*([int(800*math.sin(2*math.pi*440*n/48000))]*2)) for n in range(48000)))
run(u+['busctl','--user','call','org.freedesktop.ScreenSaver','/ScreenSaver','org.freedesktop.ScreenSaver','Lock'])
for n in a.seconds:
    display('off');state(False)
    run(['sync'])
    before=(time.monotonic(),time.clock_gettime(time.CLOCK_BOOTTIME))
    print('ENTER',n,flush=True)
    # The alarm, not a userspace timeout, is responsible for waking the CPU.
    rc=subprocess.run(['rtcwake','-m','mem','-s',str(n)]).returncode
    after=(time.monotonic(),time.clock_gettime(time.CLOCK_BOOTTIME))
    paused=(after[1]-before[1])-(after[0]-before[0])
    print('RESUME',n,'rc',rc,'suspended_seconds',round(paused,3),flush=True)
    assert rc==0 and paused>.5
    assert Path('/proc/sys/kernel/random/boot_id').read_text().strip()==boot
    display('on');state(True)
    run(u+['paplay','/run/mrr-suspend-tone.wav'])
    run(['systemctl','is-active','sddm','mrr-display-backlight'])
    print('PASS',n,'display and playback',flush=True)
print(Path('/sys/kernel/debug/suspend_stats').read_text(),flush=True)
print('END',flush=True)
