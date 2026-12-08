#!/usr/bin/env python3
"""List, hash and diff newc cpio archives (gzip or plain).

Used to prove that an initramfs candidate is an additive change to the payload
it was derived from: same entries plus a named set of additions, and only the
declared files modified.

Usage:
  scripts/inspect-initramfs.py list  <archive> [--extract FILE]
  scripts/inspect-initramfs.py diff  <base> <candidate>
  scripts/inspect-initramfs.py get   <archive> <path> [--out FILE]
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import sys
from pathlib import Path

MAGIC = b"070701"


def _read(data: bytes):
    pos = 0
    while True:
        if data[pos:pos + 6] != MAGIC:
            if data[pos:pos + 6] == b"070707":
                raise ValueError("old binary/odc cpio format is not supported")
            raise ValueError(f"bad cpio magic at {pos}: {data[pos:pos + 6]!r}")
        fields = [int(data[pos + 6 + i * 8:pos + 14 + i * 8], 16) for i in range(13)]
        mode, _uid, _gid, _nlink, _mtime, size = fields[1], fields[2], fields[3], fields[4], fields[5], fields[6]
        namesize = fields[11]
        name_start = pos + 110
        # Legacy project ramdisks may use a zero namesize header followed by a
        # raw TRAILER!!! string.  Treat it as end-of-archive; newly generated
        # candidates are normalized to a regular newc trailer.
        if namesize == 0 and data[name_start:name_start + 11] == b"TRAILER!!!\0":
            return
        if namesize == 0:
            raise ValueError(f"invalid zero namesize at {pos}")
        name = data[name_start:name_start + namesize - 1].decode("utf-8", "surrogateescape")
        pos = name_start + namesize
        pos = (pos + 3) & ~3
        body = data[pos:pos + size]
        pos = (pos + size + 3) & ~3
        if name == "TRAILER!!!":
            return
        yield name, mode, body


def load(path: Path) -> dict[str, tuple[int, bytes]]:
    raw = path.read_bytes()
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    out: dict[str, tuple[int, bytes]] = {}
    for name, mode, body in _read(raw):
        norm = name[2:] if name.startswith("./") else name.lstrip("/")
        out[norm] = (mode, body)
    return out


def sha(body: bytes) -> str:
    return hashlib.sha256(body).hexdigest()


def cmd_list(args) -> int:
    tree = load(Path(args.archive))
    print(f"{args.archive}: {len(tree)} entries")
    for name in sorted(tree):
        mode, body = tree[name]
        kind = "d" if (mode & 0o170000) == 0o040000 else "f"
        if kind == "f":
            print(f"  {kind} {mode & 0o7777:04o} {len(body):>9} {sha(body)[:16]} {name}")
        else:
            print(f"  {kind} {mode & 0o7777:04o} {'':>9} {'':<16} {name}")
    return 0


def cmd_diff(args) -> int:
    base = load(Path(args.base))
    cand = load(Path(args.candidate))
    added = sorted(set(cand) - set(base))
    removed = sorted(set(base) - set(cand))
    changed = sorted(n for n in set(base) & set(cand)
                     if base[n] != cand[n])
    print(f"base      {args.base}: {len(base)} entries")
    print(f"candidate {args.candidate}: {len(cand)} entries")
    print(f"\nadded ({len(added)})")
    for n in added:
        print(f"  + {n}")
    print(f"\nremoved ({len(removed)})")
    for n in removed:
        print(f"  - {n}")
    print(f"\nchanged ({len(changed)})")
    for n in changed:
        mode_b, body_b = base[n]
        mode_c, body_c = cand[n]
        note = "" if mode_b == mode_c else f"  mode {mode_b & 0o7777:04o}->{mode_c & 0o7777:04o}"
        print(f"  ~ {n}  {len(body_b)}->{len(body_c)} bytes{note}")
    return 0 if not removed else 1


def cmd_get(args) -> int:
    tree = load(Path(args.archive))
    key = args.path.lstrip("./") if args.path.startswith("./") else args.path.lstrip("/")
    if key not in tree:
        print(f"not in archive: {args.path}", file=sys.stderr)
        return 1
    body = tree[key][1]
    if args.out:
        Path(args.out).write_bytes(body)
        print(f"{len(body)} bytes -> {args.out}")
    else:
        sys.stdout.buffer.write(body)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("list"); p.add_argument("archive"); p.set_defaults(fn=cmd_list)
    p = sub.add_parser("diff"); p.add_argument("base"); p.add_argument("candidate"); p.set_defaults(fn=cmd_diff)
    p = sub.add_parser("get"); p.add_argument("archive"); p.add_argument("path"); p.add_argument("--out"); p.set_defaults(fn=cmd_get)
    args = ap.parse_args()
    return args.fn(args)


if __name__ == "__main__":
    raise SystemExit(main())
