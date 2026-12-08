#!/usr/bin/env python3
"""Replace one regular file in a gzip cpio initramfs."""
from __future__ import annotations
import argparse, gzip

H = 110

def entries(data):
    i = 0
    while True:
        h = data[i:i + H]
        if h[:6] not in (b"070701", b"070702"):
            raise SystemExit(f"bad cpio header at {i}")
        f = [int(h[6 + j * 8:14 + j * 8], 16) for j in range(13)]
        ns, fs = f[11], f[6]
        a = i + H
        if ns == 0 and data[a:a + 11] == b"TRAILER!!!\0":
            yield h, b"TRAILER!!!", b""
            return
        if ns == 0:
            raise SystemExit(f"invalid zero namesize at {i}")
        n = data[a:a + ns - 1]
        b = (a + ns + 3) & ~3
        yield h, n, data[b:b + fs]
        i = (b + fs + 3) & ~3
        if n == b"TRAILER!!!":
            return

def emit(h, n, body, out):
    hh = bytearray(h)
    hh[54:62] = b"%08X" % len(body)
    hh[94:102] = b"%08X" % (len(n) + 1)
    out += hh + n + b"\0"
    while len(out) % 4: out += b"\0"
    out += body
    while len(out) % 4: out += b"\0"

ap = argparse.ArgumentParser()
ap.add_argument("src"); ap.add_argument("name"); ap.add_argument("replacement"); ap.add_argument("out")
a = ap.parse_args()
raw = gzip.open(a.src, "rb").read()
new = open(a.replacement, "rb").read()
target = a.name.encode()
out = bytearray(); found = False
for h, n, body in entries(raw):
    if n == target:
        body = new; found = True
    emit(h, n, body, out)
if not found: raise SystemExit(f"target not found: {a.name}")
with gzip.GzipFile(a.out, "wb", compresslevel=9, mtime=0) as g:
    g.write(out)
print(f"replaced {a.name}: {len(new)} bytes -> {a.out}")
