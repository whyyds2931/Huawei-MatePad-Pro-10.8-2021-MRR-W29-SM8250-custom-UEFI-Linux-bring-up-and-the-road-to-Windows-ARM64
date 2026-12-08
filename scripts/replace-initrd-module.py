#!/usr/bin/env python3
"""Replace one regular file in a gzip cpio initramfs without rebuilding it."""
from __future__ import annotations
import argparse, gzip

H = 110

def parse(data):
    i = 0
    while True:
        h = data[i:i+H]
        if h[:6] not in (b"070701", b"070702"):
            raise SystemExit(f"bad cpio header at {i}")
        f = [int(h[6+j*8:14+j*8], 16) for j in range(13)]
        ns, fs = f[11], f[6]
        a = i + H
        # Some older project ramdisks were terminated with a newc header whose
        # namesize field is zero, followed directly by the TRAILER!!! string.
        # Accept that legacy form, then let emit() normalize it to a standard
        # newc trailer entry with namesize == len("TRAILER!!!") + 1.
        if ns == 0 and data[a:a+11] == b"TRAILER!!!\0":
            yield h, b"TRAILER!!!", b""
            break
        if ns == 0:
            raise SystemExit(f"invalid zero namesize at {i}")
        n = data[a:a+ns-1]
        b = (a + ns + 3) & ~3
        body = data[b:b+fs]
        yield h, n, body
        i = (b + fs + 3) & ~3
        if n == b"TRAILER!!!":
            break

def emit(h, n, body, out):
    hh = bytearray(h)
    hh[54:62] = b"%08X" % len(body)
    hh[94:102] = b"%08X" % (len(n) + 1)
    out += hh + n + b"\0"
    while len(out) % 4: out += b"\0"
    out += body
    while len(out) % 4: out += b"\0"

ap = argparse.ArgumentParser()
ap.add_argument("src"); ap.add_argument("replacement"); ap.add_argument("out")
a = ap.parse_args()
raw = gzip.open(a.src, "rb").read()
new = open(a.replacement, "rb").read()
out = bytearray(); found = False
for h, n, body in parse(raw):
    if n == b"lib/modules/f2fs_mrr_userdata.ko":
        body = new; found = True
    emit(h, n, body, out)
if not found: raise SystemExit("target module not found")
with gzip.GzipFile(a.out, "wb", compresslevel=9, mtime=0) as g:
    g.write(out)
print(f"replaced module: {len(new)} bytes; output: {a.out}")
