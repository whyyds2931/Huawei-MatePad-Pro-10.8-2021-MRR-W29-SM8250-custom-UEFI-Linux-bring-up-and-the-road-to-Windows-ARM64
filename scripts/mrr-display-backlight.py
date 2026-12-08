#!/usr/bin/env python3
"""Synchronize the panel backlight with DRM DPMS.

The W29 carries two independently usable backlight controllers:

  ktz8866-backlight   the panel's DT-bound backlight (11-bit, max 2047)
  mrr_rt8555_diag     the paired RT8555 bring-up path (10-bit, max 910)

Only one of them is registered at a time: when the ktz8866 device node is
enabled, the initramfs probe leaves the RT8555 module alone so the two
controllers never drive the same LED string.  Pick whichever node exists
and own only bl_power; PowerDevil keeps owning brightness.
"""
import time
from pathlib import Path

CANDIDATES = ('ktz8866-backlight', 'mrr_rt8555_diag')
BASE = Path('/sys/class/backlight')


def find_power():
    for name in CANDIDATES:
        candidate = BASE / name / 'bl_power'
        if candidate.exists():
            return candidate
    return None


def find_connector():
    found = list(Path('/sys/class/drm').glob('card*-DSI-*/dpms'))
    return found[0] if len(found) == 1 else None


last_error = 0
last_state = None
power = find_power()
while True:
    try:
        if power is None or not power.exists():
            power = find_power()
        connector = find_connector()
        if connector is not None and power is not None:
            state = connector.read_text().strip()
            if state in ('On', 'Off', 'Standby', 'Suspend'):
                expected = 0 if state == 'On' else 4
                if int(power.read_text()) != expected:
                    power.write_text(str(expected))
                if state != last_state:
                    print(f'{power.parent.name}: DPMS={state} bl_power={expected}',
                          flush=True)
                    last_state = state
    except (OSError, ValueError) as exc:
        now = time.monotonic()
        if now - last_error > 10:
            print(f'backlight sync failed: {exc}', flush=True)
            last_error = now
    time.sleep(.1)
