#!/usr/bin/env python3
"""On-device desktop microphone tone test. Acoustic evidence, not speech signoff.

Plays two tones via MatePad speakers and records the explicit internal source.
Requires the installed microphone configuration and an active mrr desktop.
"""
import array
import cmath
import json
import math
import os
from pathlib import Path
import pwd
import signal
import struct
import subprocess
import tempfile
import time
import wave

user = pwd.getpwnam('mrr')
prefix = ['runuser', '-u', user.pw_name, '--', 'env',
          f'XDG_RUNTIME_DIR=/run/user/{user.pw_uid}']
directory = Path(tempfile.mkdtemp(prefix='mrr-mic-verify-'))
os.chown(directory, user.pw_uid, user.pw_gid)
tone, recording = directory / 'stimulus.wav', directory / 'capture.raw'
with wave.open(str(tone), 'wb') as f:
    f.setparams((2, 2, 48000, 0, 'NONE', 'not compressed'))
    f.writeframes(b''.join(struct.pack('<hh', *(
        int(4000 * math.sin(2 * math.pi * (440 if i < 96000 else 880) * i / 48000)),
    ) * 2) for i in range(192000)))

proc = subprocess.Popen(prefix + ['parecord', '--device=mrr_microphone',
    '--format=s16le', '--rate=48000', '--channels=1', '--raw', str(recording)],
    start_new_session=True)
try:
    time.sleep(2)
    subprocess.run(prefix + ['paplay', '--device=mrr_speakers', str(tone)],
                   check=True, timeout=10)
    time.sleep(2)
finally:
    if proc.poll() is None:
        os.killpg(proc.pid, signal.SIGINT)
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
        proc.wait()

samples = array.array('h', recording.read_bytes())
results = []
for start in range(0, len(samples) - 23999, 24000):
    chunk = samples[start:start + 24000]
    amplitudes = [2 * abs(sum(v * cmath.exp(-2j * math.pi * f * i / 48000)
                  for i, v in enumerate(chunk))) / len(chunk) for f in (440, 880)]
    results.append({'second': start / 48000,
        'rms': round(math.sqrt(sum(v*v for v in chunk) / len(chunk)), 2),
        'tone440': round(amplitudes[0], 2), 'tone880': round(amplitudes[1], 2)})
valid440 = [r for r in results if r['tone440'] > max(20, 8*r['tone880'])]
valid880 = [r for r in results if r['tone880'] > max(20, 8*r['tone440'])]
passed = (len(samples) >= 5 * 48000 and len(valid440) >= 2 and
          len(valid880) >= 2 and valid440[0]['second'] < valid880[0]['second'])
report = {'boot_id': Path('/proc/sys/kernel/random/boot_id').read_text().strip(),
          'source': 'mrr_microphone', 'frames': len(samples),
          'directory': str(directory), 'segments': results,
          'tone_test_passed': passed,
          'limitation': 'External speech and reboot/suspend require separate verification.'}
(directory / 'result.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
raise SystemExit(0 if passed else 1)
