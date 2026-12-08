#!/usr/bin/env python3
"""Read only MACWLAN/MACBT from Huawei NVE, checking slot and item CRC32C.

Format and slot selection: Huawei hw_nve.[ch]. Never opens the input for
writing and never exports unrelated NV items. Physical input must be nvme.
"""
import argparse
import json
from pathlib import Path
import re
import stat
import struct

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('source', type=Path)
args = parser.parse_args()
source = args.source.resolve()
if stat.S_ISBLK(source.stat().st_mode):
    assert 'PARTNAME=nvme' in (Path('/sys/class/block')/source.name/'uevent').read_text().splitlines()
    assert (Path('/sys/class/block')/source.name/'size').read_text().strip() == '10240'
elif source.stat().st_size != 0x500000:
    raise SystemExit('Expected a 5 MiB nvme image')

table = []
for n in range(256):
    c = n
    for bit in range(8):
        c = (c >> 1) ^ (0x82f63b78 if c & 1 else 0)
    table.append(c)

def crc32c(data):
    c = 0xffffffff
    for byte in data:
        c = table[(c ^ byte) & 255] ^ (c >> 8)
    return c ^ 0xffffffff

def mac(data):
    text = data.rstrip(b'\0').decode('ascii', errors='replace')
    if re.fullmatch('[0-9a-fA-F]{12}', text):
        raw = bytes.fromhex(text)
    elif re.fullmatch('(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}', text):
        raw = bytes.fromhex(text.replace(':', ''))
    elif len(data) == 6:
        raw = data
    else:
        raise ValueError('Unrecognized MAC encoding')
    if len(raw) != 6 or raw[0] & 1 or raw in (bytes(6), b'\xff'*6):
        raise ValueError('Invalid unicast MAC')
    return ':'.join(f'{v:02X}' for v in raw)

valid = []
with source.open('rb') as stream:
    for slot in range(1, 8):
        stream.seek(slot * 0x20000)
        blob = stream.read(0x20000)
        if len(blob) != 0x20000:
            raise SystemExit('Short NV read')
        header = blob[-128:]
        if not header.startswith(b'Hisi-NV-Partition\0'):
            continue
        count = struct.unpack_from('<I', header, 44)[0]
        crc_support = struct.unpack_from('<I', header, 52)[0]
        age = struct.unpack_from('<I', header, 124)[0]
        if not 1 <= count <= 1023 or not age or crc_support != 2:
            continue
        records = {}
        good = True
        for n in range(count):
            record = blob[n*128:(n+1)*128]
            number, name, prop, size, crc = struct.unpack_from('<I8sIII', record)
            if number != n or size > 104 or crc32c(record[:20]+record[24:]) != crc:
                good = False
                break
            name = name.rstrip(b'\0')
            if name in (b'MACWLAN', b'MACBT', b'MACADDR'):
                try:
                    records[name.decode()] = mac(record[24:24+size])
                except ValueError:
                    records[name.decode()] = None
        if good:
            valid.append({'slot': slot, 'age': age, 'crc32c': 'all items verified', **records})
if not valid:
    raise SystemExit('No valid CRC-checked NVE slot')
print(json.dumps(max(valid, key=lambda item: item['age']), indent=2))
