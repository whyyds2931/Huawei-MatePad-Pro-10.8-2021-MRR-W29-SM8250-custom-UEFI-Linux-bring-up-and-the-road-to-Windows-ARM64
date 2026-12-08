#!/usr/bin/env python3
"""Rebuild the MRR restore initramfs from the diagnostic one.

The diagnostic ESP already carries everything the restore shell needs: busybox,
e2fsck, the f2fs writer and the mrr-* helpers. The only thing wrong with it is
init, which starts the touch driver, the backlight and the desktop.

So instead of assembling a new cpio from scratch (which previously lost the
kernel modules and produced an initramfs that could not mount f2fs), this
copies every entry byte for byte and replaces exactly one file: init.

Usage:
    python3 scripts/build-restore-initramfs.py \
        --src out/_tmp/esp-initrd.cpio \
        --init out/restore-esp/init \
        --out out/restore-esp/restore-INITRD.IMG
"""
from __future__ import annotations

import argparse
import gzip
import os
import sys

HEADER_LEN = 110
MAGIC = (b"070701", b"070702")


def fields(header: bytes) -> list[int]:
    return [int(header[6 + i * 8:14 + i * 8], 16) for i in range(13)]


def set_filesize(header: bytes, size: int) -> bytes:
    h = bytearray(header)
    h[54:62] = b"%08X" % size
    return bytes(h)


def parse(data: bytes):
    """Yield (header, name, body) tuples until TRAILER."""
    i = 0
    while i + HEADER_LEN <= len(data):
        if data[i:i + 6] not in MAGIC:
            raise SystemExit("bad cpio magic at offset %d" % i)
        header = data[i:i + HEADER_LEN]
        f = fields(header)
        namesize, filesize = f[11], f[6]
        name_start = i + HEADER_LEN
        name = data[name_start:name_start + namesize - 1]
        body_start = (name_start + namesize + 3) & ~3
        body = data[body_start:body_start + filesize]
        yield header, name, body
        i = (body_start + filesize + 3) & ~3
        if name == b"TRAILER!!!":
            return


def emit(header: bytes, name: bytes, body: bytes, out: bytearray) -> None:
    out += header
    out += name + b"\x00"
    while len(out) % 4:
        out += b"\x00"
    out += body
    while len(out) % 4:
        out += b"\x00"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--init", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    with open(args.src, "rb") as f:
        src = f.read()
    init_body = open(args.init, "rb").read()

    out = bytearray()
    replaced = False
    count = 0
    total = 0
    for header, name, body in parse(src):
        if name == b"init":
            header = set_filesize(header, len(init_body))
            # make sure it stays executable
            h = bytearray(header)
            h[14:22] = b"%08X" % 0o100755
            header = bytes(h)
            body = init_body
            replaced = True
        emit(header, name, body, out)
        count += 1
        total += len(body)

    if not replaced:
        raise SystemExit("init not found in source cpio")

    raw = bytes(out)
    with gzip.GzipFile(args.out, "wb", compresslevel=9, mtime=0) as gz:
        gz.write(raw)

    print("entries copied   : %d" % count)
    print("payload bytes    : %d" % total)
    print("cpio bytes       : %d" % len(raw))
    print("gzip bytes       : %d" % os.path.getsize(args.out))
    print("init replaced    : %d bytes" % len(init_body))
    return 0


if __name__ == "__main__":
    sys.exit(main())
