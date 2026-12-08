#!/usr/bin/env python3
"""Exercise short playback, peak meters and idle/reopen with bounded timeouts."""
import argparse, json, math, struct, subprocess, time, wave
from pathlib import Path
p=argparse.ArgumentParser()
p.add_argument('--rounds',type=int,default=8)
a=p.parse_args()
u=['runuser','-u','mrr','--','env','XDG_RUNTIME_DIR=/run/user/1001','DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus']
work=Path('/run/mrr-audio-lifecycle')
work.mkdir(exist_ok=True)
tone=work/'short.wav'
with wave.open(str(tone),'wb') as f:
    f.setparams((2,2,48000,0,'NONE','not compressed'))
    f.writeframes(b''.join(struct.pack('<hh',v,v) for i in range(24000) for v in [int(700*math.sin(i*2*math.pi*440/48000))]))
rec=None
try:
    for i in range(a.rounds):
        if i%3==1:
            # Discard captured data immediately; exercise the level-meter path.
            rec=subprocess.Popen(u+['parecord','--raw','--format=float32le','--rate=25','--channels=1','--device=mrr_microphone'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            time.sleep(.3)
        t=time.monotonic()
        try:
            result=subprocess.run(u+['paplay','--device=mrr_speakers',str(tone)],capture_output=True,timeout=5)
            print('round',i+1,'rc',result.returncode,'seconds',round(time.monotonic()-t,2),flush=True)
            if result.returncode: raise RuntimeError(result.stderr.decode())
        except subprocess.TimeoutExpired:
            print('FAIL playback timed out; PCM:',Path('/proc/asound/card0/pcm0p/sub0/status').read_text(),flush=True)
            raise
        finally:
            if rec:
                rec.terminate(); rec.wait(timeout=3); rec=None
        time.sleep(6 if i%3==2 else .25)
    print('PASS: playback completed across meter activation and idle/reopen.',flush=True)
finally:
    if rec:
        rec.terminate();rec.wait(timeout=3)
