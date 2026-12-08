#!/usr/bin/env python3
"""Bounded playback scheduler-delay check; always resume PipeWire in finally."""
import math, os, signal, struct, subprocess, time, wave
from pathlib import Path
u=['runuser','-u','mrr','--','env','XDG_RUNTIME_DIR=/run/user/1001','DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus']
pid=int(subprocess.check_output(u+['systemctl','--user','show','pipewire.service','-p','MainPID','--value']))
assert pid>1 and Path(f'/proc/{pid}/comm').read_text().strip()=='pipewire'
tone=Path('/run/mrr-audio-underrun.wav')
with wave.open(str(tone),'wb') as f:
    f.setparams((2,2,48000,0,'NONE','not compressed'))
    f.writeframes(b''.join(struct.pack('<hh',v,v) for i in range(48000*5) for v in [int(600*math.sin(i*2*math.pi*440/48000))]))
player=subprocess.Popen(u+['paplay','--device=mrr_speakers',str(tone)],stdout=subprocess.PIPE,stderr=subprocess.PIPE)
try:
    time.sleep(1)
    print('before delay',Path('/proc/asound/card0/pcm0p/sub0/status').read_text(),flush=True)
    try:
        os.kill(pid,signal.SIGSTOP)
        time.sleep(.25)
    finally:
        os.kill(pid,signal.SIGCONT)
    for i in range(3):
        time.sleep(.5)
        print('after delay',i,Path('/proc/asound/card0/pcm0p/sub0/status').read_text(),flush=True)
    try:
        _,err=player.communicate(timeout=7)
        print('playback rc',player.returncode,err.decode(),flush=True)
        assert player.returncode==0
    except subprocess.TimeoutExpired:
        print('FAIL: playback did not recover after 250 ms scheduling delay',flush=True)
        raise
finally:
    if player.poll() is None:
        player.terminate();player.communicate(timeout=3)
