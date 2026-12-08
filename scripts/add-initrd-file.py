#!/usr/bin/env python3
"""Add one regular file to a gzip newc initramfs without changing other entries."""
from __future__ import annotations

import argparse
import gzip
from pathlib import Path

HEADER_LEN = 110


def parse(data: bytes):
    pos = 0
    while True:
        header = data[pos:pos + HEADER_LEN]
        if header[:6] not in (b"070701", b"070702"):
            raise SystemExit(f"bad cpio header at {pos}")
        fields = [int(header[6 + i * 8:14 + i * 8], 16) for i in range(13)]
        size, namesize = fields[6], fields[11]
        name_start = pos + HEADER_LEN
        if namesize == 0 and data[name_start:name_start + 11] == b"TRAILER!!!\0":
            return
        if namesize == 0:
            raise SystemExit(f"invalid zero namesize at {pos}")
        name = data[name_start:name_start + namesize - 1]
        body_start = (name_start + namesize + 3) & ~3
        body = data[body_start:body_start + size]
        pos = (body_start + size + 3) & ~3
        if name == b"TRAILER!!!":
            return
        yield header, name, body


def emit(header: bytes, name: bytes, body: bytes, out: bytearray) -> None:
    h = bytearray(header)
    h[54:62] = b"%08X" % len(body)
    h[94:102] = b"%08X" % (len(name) + 1)
    out += h + name + b"\0"
    while len(out) % 4:
        out += b"\0"
    out += body
    while len(out) % 4:
        out += b"\0"


def new_header(mode: int, size: int, namesize: int) -> bytes:
    fields = [0x7FFF0001, mode, 0, 0, 1, 0, size, 0, 0, 0, 0, namesize, 0]
    return b"070701" + b"".join(b"%08X" % value for value in fields)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("name")
    ap.add_argument("file")
    ap.add_argument("out")
    ap.add_argument("--mode", default="0755")
    args = ap.parse_args()

    target = args.name.lstrip("/").encode()
    body = Path(args.file).read_bytes()
    raw = gzip.open(args.src, "rb").read()
    out = bytearray()
    count = 0
    for header, name, existing in parse(raw):
        if name == target:
            raise SystemExit(f"target already exists: {args.name}")
        emit(header, name, existing, out)
        count += 1

    mode = 0o100000 | int(args.mode, 8)
    emit(new_header(mode, len(body), len(target) + 1), target, body, out)
    trailer = b"TRAILER!!!"
    emit(new_header(0, 0, len(trailer) + 1), trailer, b"", out)
    with gzip.GzipFile(args.out, "wb", compresslevel=9, mtime=0) as stream:
        stream.write(out)
    print(f"added {args.name}: {len(body)} bytes; {count + 1} payload entries -> {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
