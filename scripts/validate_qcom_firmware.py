#!/usr/bin/env python3
"""Validate ELF32 Qualcomm split firmware as consumed by qcom_mdt_load.

Checks structure and segment completeness, not the device's secure signature.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct


def sha256(path):
    h = hashlib.sha256()
    with Path(path).open('rb') as f:
        for block in iter(lambda: f.read(8 << 20), b''):
            h.update(block)
    return h.hexdigest()


def validate(path, full_elf=None):
    path = Path(path)
    data = path.read_bytes()
    if len(data) < 52 or data[:7] != b'\x7fELF\x01\x01\x01':
        raise ValueError(f'{path}: expected ELF32 little endian')
    e = struct.unpack_from('<16sHHIIIIIHHHHHH', data)
    phoff, phsize, count = e[5], e[9], e[10]
    if e[8] != 52 or phsize != 32 or count < 2 or phoff + count * 32 > len(data):
        raise ValueError(f'{path}: invalid program header table')
    if (e[11] or e[12]) and (e[11] != 40 or e[6] + e[11] * e[12] > len(data)):
        raise ValueError(f'{path}: invalid section table')
    headers = [struct.unpack_from('<8I', data, phoff + i * 32) for i in range(count)]
    hashes = [i for i, p in enumerate(headers) if p[6] & 0x7000000 == 0x2000000]
    if headers[0][0] == 1 or len(hashes) != 1:
        raise ValueError(f'{path}: missing Qualcomm metadata/hash segment')
    if headers[0][4] + headers[hashes[0]][4] != len(data):
        raise ValueError(f'{path}: not a packed split MDT')
    full = Path(full_elf).read_bytes() if full_elf else None
    result = []
    ranges = []
    for i, p in enumerate(headers):
        ptype, offset, vaddr, addr, size, memsz, flags, align = p
        loadable = ptype == 1 and flags & 0x7000000 != 0x2000000 and memsz > 0
        segment = path.with_suffix(f'.b{i:02d}')
        if size:
            if not segment.is_file() or segment.stat().st_size != size:
                raise ValueError(f'{segment}: missing or truncated ({size} bytes required)')
            blob = segment.read_bytes()
            if full is not None and full[offset:offset + size] != blob:
                raise ValueError(f'{segment}: differs from full ELF segment')
            if i == 0 and data[:size] != blob:
                raise ValueError(f'{segment}: ELF metadata mismatch')
            if i in hashes and data[headers[0][4]:] != blob:
                raise ValueError(f'{segment}: MDT hash table mismatch')
        if loadable:
            if size > memsz:
                raise ValueError(f'{segment}: filesz exceeds memsz')
            ranges.append((addr, (addr + memsz + 4095) & ~4095))
        result.append(dict(index=i, size=size, memory_size=memsz, physical_address=addr,
                           flags=hex(flags), loadable=loadable))
    if not ranges:
        raise ValueError(f'{path}: no loadable segments')
    return dict(name=path.name, sha256=sha256(path), segments=result,
                memory_bytes=max(r[1] for r in ranges) - min(r[0] for r in ranges),
                signature_verified_on_device=False)


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('mdt', type=Path)
    ap.add_argument('--elf', type=Path)
    args = ap.parse_args()
    print(json.dumps(validate(args.mdt, args.elf), indent=2))
