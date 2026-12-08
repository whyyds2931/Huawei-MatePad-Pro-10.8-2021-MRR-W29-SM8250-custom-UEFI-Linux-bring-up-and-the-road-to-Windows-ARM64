#!/usr/bin/env python3
"""List a FIT (flattened image tree) image without u-boot tools.

Prints the device tree, and for every /images/* node the payload offset,
length and SHA-256 inside the containing file, so a flash bundle can be
checked against the artifacts it was built from.

Usage:
  scripts/inspect-fit.py <file> [--offset N] [--extract DIR]
"""
from __future__ import annotations

import argparse
import hashlib
import struct
import sys
from pathlib import Path

FDT_MAGIC = 0xD00DFEED
BEGIN_NODE, END_NODE, PROP, NOP, END = 1, 2, 3, 4, 9


class Node:
    def __init__(self, name: str, parent: "Node | None" = None):
        self.name = name
        self.parent = parent
        self.props: dict[str, bytes] = {}
        self.children: list[Node] = []

    @property
    def path(self) -> str:
        parts = []
        node: Node | None = self
        while node is not None and node.name:
            parts.append(node.name)
            node = node.parent
        return "/" + "/".join(reversed(parts))


def parse(blob: bytes, base: int) -> tuple[Node, int]:
    magic, total, off_struct, off_strings = struct.unpack_from(">4I", blob, 0)
    if magic != FDT_MAGIC:
        raise ValueError(f"not an FDT at offset {base:#x} (magic {magic:#x})")
    root = Node("")
    cur = root
    pos = off_struct
    first = True
    while True:
        (tok,) = struct.unpack_from(">I", blob, pos)
        pos += 4
        if tok == BEGIN_NODE:
            end = blob.index(b"\0", pos, pos + 4096)
            name = blob[pos:end].decode("utf-8", "replace")
            pos = (end + 1 + 3) & ~3
            if first:
                # The outermost BEGIN_NODE is the root itself, not a child.
                first = False
                continue
            node = Node(name, cur)
            cur.children.append(node)
            cur = node
        elif tok == END_NODE:
            if cur.parent is not None:
                cur = cur.parent
        elif tok == PROP:
            length, nameoff = struct.unpack_from(">II", blob, pos)
            pos += 8
            name_end = blob.index(b"\0", off_strings + nameoff)
            pname = blob[off_strings + nameoff:name_end].decode("ascii", "replace")
            value = blob[pos:pos + length]
            # Record absolute offsets: the property payload points straight at
            # the appended kernel/ramdisk/dtb bytes, which is how we hash them.
            cur.props[pname] = value
            cur.props[f"{pname}\0abs"] = struct.pack(">I", pos)
            pos = (pos + length + 3) & ~3
        elif tok == NOP:
            continue
        elif tok == END:
            break
        else:
            raise ValueError(f"bad FDT token {tok} at {base + pos - 4:#x}")
    return root, total


def payload_offset(node: Node, key: str) -> int:
    return struct.unpack(">I", node.props[f"{key}\0abs"])[0]


def walk(node: Node, depth: int = 0) -> None:
    if node.name:
        print("  " * depth + node.name)
    for k, v in node.props.items():
        if k.endswith("\0abs"):
            continue
        if k in ("data",):
            print("  " * (depth + 1) + f"{k}: <{len(v)} bytes>")
        elif len(v) <= 64 and all(32 <= c < 127 or c == 0 for c in v):
            text = v.rstrip(b"\0").decode("ascii", "replace")
            print("  " * (depth + 1) + f'{k} = "{text}"')
        else:
            print("  " * (depth + 1) + f"{k}: <{len(v)} bytes>")
    for child in node.children:
        walk(child, depth + 1)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("file", type=Path)
    ap.add_argument("--offset", type=lambda s: int(s, 0), default=0,
                    help="byte offset of the FIT inside the file")
    ap.add_argument("--extract", type=Path, default=None,
                    help="write the payloads into this directory")
    args = ap.parse_args()

    blob = args.file.read_bytes()
    root, total = parse(blob[args.offset:], args.offset)
    print(f"file      : {args.file} ({len(blob)} bytes)")
    print(f"fit offset: {args.offset:#x}  size: {total} bytes")
    walk(root)

    images = next((c for c in root.children if c.name == "images"), None)
    if not images:
        print("no /images node", file=sys.stderr)
        return 1

    print("\npayloads")
    status = 0
    if args.extract:
        args.extract.mkdir(parents=True, exist_ok=True)
    for img in images.children:
        if "data" not in img.props:
            continue
        off = args.offset + payload_offset(img, "data")
        size = len(img.props["data"])
        digest = hashlib.sha256(blob[off:off + size]).hexdigest()
        kind = img.props.get("type", b"?").rstrip(b"\0").decode("ascii", "replace")
        comp = img.props.get("compression", b"?").rstrip(b"\0").decode("ascii", "replace")
        print(f"  {img.name:<10} {kind:<8} {comp:<5} off={off:#010x} "
              f"len={size:>9} sha256={digest}")
        # mkimage stores the payload digest in hash-1; a mismatch means the
        # flash bundle and the artifacts it claims to contain disagree.
        recorded = next((c.props.get("value") for c in img.children
                         if c.name.startswith("hash")), None)
        if recorded is not None:
            ok = recorded.hex() == digest
            print(f"             hash-node {'matches' if ok else 'MISMATCH'}")
            if not ok:
                print(f"             recorded {recorded.hex()}", file=sys.stderr)
                status = 1
        if args.extract:
            suffix = ".gz" if comp in ("gzip",) else ""
            out = args.extract / f"{img.name}{suffix}"
            out.write_bytes(blob[off:off + size])
            print(f"             -> {out}")

    tail = blob[args.offset + total:]
    if tail:
        nonzero = sum(1 for b in tail if b)
        note = "all zero (padding)" if not nonzero else "%d non-zero bytes" % nonzero
        print("\ntrailing %d bytes after FIT: %s" % (len(tail), note))
        if nonzero:
            status = 1
    return status


if __name__ == "__main__":
    raise SystemExit(main())
