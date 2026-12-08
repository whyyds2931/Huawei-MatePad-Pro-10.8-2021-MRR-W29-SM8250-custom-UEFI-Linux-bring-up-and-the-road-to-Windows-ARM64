#!/usr/bin/env python3
"""Offline structural validator for the generated AW882xx ACF bridge."""
from __future__ import annotations

import struct
import sys
from pathlib import Path

HDR = struct.Struct('<I24s16s4sIIIIIIII')
DDE = struct.Struct('<I16sHHHHIIII32sIIIII')


def crc8(data: bytes) -> int:
    crc = 0
    for value in data:
        for _ in range(8):
            if (crc ^ value) & 1:
                crc = ((crc ^ 0x18) >> 1) | 0x80
            else:
                crc >>= 1
            value >>= 1
    return crc


def main(path: str) -> None:
    blob = Path(path).read_bytes()
    header = HDR.unpack_from(blob)
    assert header[0] == 0x0A15F908, 'bad ACF id'
    assert header[5] == DDE.size * header[6], 'bad DDE table size'
    assert header[7] == HDR.size == 80, 'bad header offset'
    assert header[8] == 0x01000000, 'not ACF v1'
    count = header[6]
    assert count == 32, f'unexpected DDE count: {count}'
    rows = [DDE.unpack_from(blob, HDR.size + i * DDE.size)
            for i in range(count)]
    addresses = {row[4] for row in rows}
    assert addresses == {0x30, 0x31, 0x32, 0x33}, addresses
    assert {row[3] for row in rows} == {3}, 'unexpected I2C bus'
    assert {row[11] for row in rows} == {0x1852}, 'unexpected chip id'
    assert all(row[6] == 0 and row[7] % 4 == 0 for row in rows)
    for row in rows:
        start, size = row[8], row[7]
        assert start + size <= len(blob), 'payload outside file'
        assert crc8(blob[start:start + size]) == row[9], 'CRC mismatch'
    assert len(blob) == max(row[8] + row[7] for row in rows)
    print(f'acf-ok: {path} ({len(blob)} bytes, {count} entries, '
          'AW88262 bus 3 addresses 0x30-0x33)')


if __name__ == '__main__':
    main(sys.argv[1])
