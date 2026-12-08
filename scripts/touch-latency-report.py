#!/usr/bin/env python3
"""Summarise a raw /dev/input/eventX dump of the MRR-W29 touch panel.

The dump is produced on the device with

    nohup timeout 180 cat /dev/input/event3 > /tmp/tap.bin 2>/dev/null &

and parsed there with

    scripts/touch-latency-report.py /tmp/tap.bin

The number that matters is the MT_X/MT_Y interval: it is the period at which
KWin receives a new finger position.  Baselines measured on this tablet:

    20 ms polling driver, 100 kHz bus : p50 14.5 ms, 16 discarded moves
     6 ms polling driver, 100 kHz bus : p50 14.5 ms, 0 discarded moves
     6 ms polling driver, 400 kHz bus : pending (see docs/i2c-touch-bus-400k-20261126.md)

Usage: touch-latency-report.py [/tmp/tap.bin]
"""
import struct
import sys
from collections import Counter

path = sys.argv[1] if len(sys.argv) > 1 else "/tmp/tap.bin"
raw = open(path, "rb").read()
count = len(raw) // 24

EV_SYN = 0x00
EV_KEY = 0x01
EV_ABS = 0x03
SYN_REPORT = 0x00
BTN_TOUCH = 0x14a
ABS_MT_POSITION_X = 0x35
ABS_MT_POSITION_Y = 0x36

events = []
for i in range(count):
    sec, usec, etype, code, value = struct.unpack_from("<qqHHi", raw, i * 24)
    events.append((sec + usec / 1e6, etype, code, value))

print("file      %s" % path)
print("bytes     %d, events %d" % (len(raw), count))
if count < 2:
    raise SystemExit("no events captured: nothing was touched while sampling")

duration = events[-1][0] - events[0][0]
print("duration  %.2f s, %.1f events/s" % (duration, count / max(duration, 1e-9)))


def gaps(ts):
    return sorted((ts[i + 1] - ts[i]) * 1000.0 for i in range(len(ts) - 1))


def report(times, label):
    if len(times) < 3:
        print("%s: too few samples" % label)
        return
    g = gaps(times)
    print("%s n=%d min=%.1f p50=%.1f p90=%.1f p99=%.1f max=%.1f ms"
          % (label, len(g), g[0], g[len(g) // 2], g[int(len(g) * .9)],
             g[int(len(g) * .99)], g[-1]))
    hist = Counter()
    for v in g:
        if v < 4:
            hist["<4"] += 1
        elif v < 7:
            hist["4-7"] += 1
        elif v < 10:
            hist["7-10"] += 1
        elif v < 15:
            hist["10-15"] += 1
        elif v < 25:
            hist["15-25"] += 1
        else:
            hist[">25"] += 1
    print("%s hist %s" % (label, dict(sorted(hist.items()))))


pos_x = [e[0] for e in events if e[1] == EV_ABS and e[2] == ABS_MT_POSITION_X]
pos_y = [e[0] for e in events if e[1] == EV_ABS and e[2] == ABS_MT_POSITION_Y]
print("MT_X=%d MT_Y=%d" % (len(pos_x), len(pos_y)))
report(pos_x, "MT_X")
report(pos_y, "MT_Y")

btn = [e for e in events if e[1] == EV_KEY and e[2] == BTN_TOUCH]
down = sum(1 for e in btn if e[3])
up = len(btn) - down
print("BTN_TOUCH=%d down=%d up=%d%s"
      % (len(btn), down, up, "" if down == up else "  <-- MISMATCHED, moves may be dropped"))

syn = [e[0] for e in events if e[1] == EV_SYN and e[2] == SYN_REPORT]
print("SYN=%d" % len(syn))
if len(syn) > 3:
    g = gaps(syn)
    print("SYN gap p50=%.1f p90=%.1f max=%.1f ms"
          % (g[len(g) // 2], g[int(len(g) * .9)], g[-1]))
