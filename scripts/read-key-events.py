#!/usr/bin/env python3
"""Read Linux input events from the three MRR hardware key devices."""
import os
import select
import struct
import time

fmt = 'llHHI'
size = struct.calcsize(fmt)
paths = ['/dev/input/event0', '/dev/input/event1', '/dev/input/event2']
names = ['power', 'volume-down', 'volume-up']
files = []
for path, name in zip(paths, names):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
        files.append((fd, name))
    except OSError as exc:
        print(f'{name}: unavailable: {exc}')
deadline = time.monotonic() + 20
try:
    while time.monotonic() < deadline:
        ready, _, _ = select.select([fd for fd, _ in files], [], [], .5)
        for fd in ready:
            data = os.read(fd, size * 8)
            for off in range(0, len(data) - size + 1, size):
                sec, usec, typ, code, value = struct.unpack_from(fmt, data, off)
                if typ != 0:
                    label = next(name for candidate, name in files if candidate == fd)
                    print(f'{label}: type={typ} code={code} value={value}')
finally:
    for fd, _ in files:
        os.close(fd)
