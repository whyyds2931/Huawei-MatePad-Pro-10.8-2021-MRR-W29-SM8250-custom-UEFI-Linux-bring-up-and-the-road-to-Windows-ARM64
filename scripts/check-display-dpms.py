#!/usr/bin/env python3
"""Two bounded DPMS cycles; preserves session/lock and never suspends the OS."""
from pathlib import Path
import subprocess
import time

prefix = ['runuser', '-u', 'mrr', '--', 'env', 'QT_QPA_PLATFORM=wayland',
          'WAYLAND_DISPLAY=wayland-1', 'XDG_RUNTIME_DIR=/run/user/1001',
          'DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus']
dpms = next(Path('/sys/class/drm').glob('card*-DSI-*/dpms'))
bl = Path('/sys/class/backlight/mrr_rt8555_diag')

def change(mode):
    subprocess.run(prefix + ['kscreen-doctor', '--dpms', mode], check=True, timeout=6,
                   stdout=subprocess.DEVNULL)
    time.sleep(1.2)
    values = [dpms.read_text().strip(), (bl/'bl_power').read_text().strip(),
              (bl/'actual_brightness').read_text().strip()]
    print(mode, values, flush=True)
    assert values[0] == ('On' if mode == 'on' else 'Off')
    assert values[1] == ('0' if mode == 'on' else '4')
    assert (int(values[2]) > 0) == (mode == 'on')
    subprocess.run(prefix + ['qdbus6', 'org.kde.KWin', '/KWin',
                            'org.freedesktop.DBus.Peer.Ping'], check=True, timeout=3)

try:
    for i in range(2):
        change('off')
        change('on')
        print('PASS', i + 1, flush=True)
finally:
    subprocess.run(prefix + ['kscreen-doctor', '--dpms', 'on'], timeout=6)
