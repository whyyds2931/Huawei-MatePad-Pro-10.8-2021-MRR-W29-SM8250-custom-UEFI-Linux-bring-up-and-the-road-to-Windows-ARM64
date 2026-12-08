#!/usr/bin/env python3
"""On-device check of desktop remix/volume at the raw four-channel sink monitor.

Requires root and a running mrr desktop. Does not open an ALSA capture device.
Monitor evidence verifies software routing, not physical speaker audibility.
"""
import array
import math
import json
from pathlib import Path
import pwd
import struct
import subprocess
import time
import wave

uid = pwd.getpwnam('mrr').pw_uid
prefix = ['runuser', '-u', 'mrr', '--', 'env', f'XDG_RUNTIME_DIR=/run/user/{uid}',
          f'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus']
raw = 'alsa_output.platform-sound.pro-output-0'
sink = 'mrr_speakers'
work = Path('/run/mrr-stereo-verification')
work.mkdir(exist_ok=True)

def run(*args):
    return subprocess.run(prefix + list(args), check=True, capture_output=True, timeout=12)

def measure(name, target, level, mute=False):
    run('pactl', 'set-sink-volume', sink, level)
    run('pactl', 'set-sink-mute', sink, str(int(mute)))
    path = work / (name + '.raw')
    with path.open('wb') as output:
        rec = subprocess.Popen(prefix + ['parecord', '--raw', '--format=float32le',
            '--rate=48000', '--channels=4', '--channel-map=aux0,aux1,aux2,aux3',
            '--no-remix', '--device=' + raw + '.monitor'], stdout=output, stderr=subprocess.PIPE)
        try:
            time.sleep(.4)
            run('pw-play', '--target=' + target, str(work / 'stereo.wav'))
            time.sleep(.2)
        finally:
            rec.terminate()
            _, err = rec.communicate(timeout=5)
    samples = array.array('f')
    samples.frombytes(path.read_bytes())
    assert len(samples) >= 48000 * 4, (name, 'short monitor', err)
    # Select the loudest one-second window, avoiding stream start/end silence.
    windows = [samples[i:i+192000] for i in range(0, len(samples)-192000+1, 48000)]
    block = max(windows, key=lambda b: sum(x*x for x in b))
    rms = [math.sqrt(sum(x*x for x in block[ch::4])/48000) for ch in range(4)]
    diff02 = max(abs(a-b) for a,b in zip(block[0::4], block[2::4]))
    diff13 = max(abs(a-b) for a,b in zip(block[1::4], block[3::4]))
    print(name, 'RMS=', [round(x, 7) for x in rms], 'pair-diff=', diff02, diff13, flush=True)
    return rms, (diff02, diff13)

with wave.open(str(work / 'stereo.wav'), 'wb') as f:
    f.setparams((2, 2, 48000, 0, 'NONE', 'not compressed'))
    f.writeframes(b''.join(struct.pack('<hh', int(1500*math.sin(2*math.pi*440*n/48000)),
        int(1500*math.sin(2*math.pi*660*n/48000))) for n in range(48000*3)))

saved = next(s for s in json.loads(run('pactl', '--format=json', 'list', 'sinks').stdout)
             if s['name'] == sink)
try:
    baseline, _ = measure('raw-stereo', raw, '70%')
    high, pairs = measure('stereo-75', sink, '75%')
    low, _ = measure('stereo-25', sink, '25%')
    muted, _ = measure('stereo-muted', sink, '75%', True)
    assert min(high) > .001, 'missing output channel'
    assert max(pairs) < 1e-6, 'duplication mismatch'
    assert all(0 < l < h/10 for l,h in zip(low, high)), 'volume does not track'
    assert max(muted) < 1e-7, 'mute does not silence all channels'
    print('PASS: L/R duplicated to all four slots; desktop volume and mute verified.', flush=True)
finally:
    run('pactl', 'set-sink-volume', sink, *(str(v['value']) for v in saved['volume'].values()))
    run('pactl', 'set-sink-mute', sink, str(int(saved['mute'])))
