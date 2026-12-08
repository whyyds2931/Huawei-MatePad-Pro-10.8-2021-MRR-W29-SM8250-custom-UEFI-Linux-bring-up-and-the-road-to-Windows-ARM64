#!/usr/bin/env python3
"""Convert Huawei's AW88262 SmartPA XML scenes to the Awinic ACF format.

The stock package carries XML scenes for ``smartpakit`` rather than the
``aw882xx_acf.bin`` requested by the community ASoC driver.  This converter
keeps that distinction explicit: it only translates register/value pairs and
does not invent calibration or DSP sections.  The result is therefore a
register-only ACF suitable for bring-up and must be validated on hardware.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
from pathlib import Path

ACF_FILE_ID = 0x0A15F908
HDR_VERSION = 0x01000000
DEV_DDE_SIZE = 96  # struct aw_cfg_dde_v_1_0_0_0
HEADER_SIZE = 80    # struct aw_cfg_hdr


def crc8(data: bytes) -> int:
    crc = 0
    for byte in data:
        for _ in range(8):
            if (crc ^ byte) & 1:
                crc = ((crc ^ 0x18) >> 1) | 0x80
            else:
                crc >>= 1
            byte >>= 1
    return crc


def scene_pairs(text: str, name: str) -> bytes:
    # The vendor spelling is SCENCE.  VALUE is a quoted, multiline list of
    # five-tuples: address, mask, value, delay, reserve.
    match = re.search(
        rf'<SCENCE\s+NAME="{re.escape(name)}"[^>]*VALUE="(.*?)"\s*/\s*>',
        text, re.S,
    )
    if not match:
        # Some vendor XML revisions put the slash and angle bracket on a
        # separate line with tabs; use the scene boundaries as a robust
        # fallback while retaining the same quoted VALUE field.
        start = text.find(f'NAME="{name}"')
        if start >= 0:
            end = text.find('/>', start)
            block = text[start:end if end >= 0 else len(text)]
            value = re.search(r'VALUE="(.*)"', block, re.S)
            if value:
                match = value
    if not match:
        raise ValueError(f"scene {name!r} not found")
    values = re.findall(r'0x([0-9a-fA-F]+)', match.group(1))
    if len(values) % 5:
        raise ValueError(f"scene {name!r} has {len(values)} fields, not tuples")
    out = bytearray()
    for i in range(0, len(values), 5):
        reg = int(values[i], 16)
        val = int(values[i + 2], 16)
        out += struct.pack('<HH', reg, val)
    return bytes(out)


def dde(*, addr: int, profile: int, profile_name: str, data: bytes,
        data_offset: int, bus: int, chip_id: int) -> bytes:
    name = f"aw88262_{addr - 0x30}".encode()[:16].ljust(16, b'\0')
    pname = profile_name.encode()[:31].ljust(32, b'\0')
    # type, name, index, bus, addr, profile, data_type(REG), size, offset,
    # crc8, profile string, chip id, reserve[4]
    return struct.pack('<I16sHHHHIIII32sIIIII',
                       0, name, addr - 0x30, bus, addr, profile,
                       0, len(data), data_offset, crc8(data), pname,
                       chip_id, 0, 0, 0, 0)


def build(xml_dir: Path, output: Path, bus: int) -> None:
    scenes = [
        'INIT_CHIP', 'POWER_ON_L', 'POWER_OFF_L', 'VOICE_POWER_ON_L',
        'VOICE_POWER_OFF_L', 'MMI_POWER_ON_SPK_ALL',
        'AT_POWER_ON_SPK_ALL', 'MMI_POWER_OFF',
    ]
    entries: list[tuple[int, int, str, bytes]] = []
    for addr in range(0x30, 0x34):
        text = (xml_dir / f'aw88262_{addr - 0x30}_configs.xml').read_text()
        for profile, name in enumerate(scenes):
            entries.append((addr, profile, name, scene_pairs(text, name)))

    table_size = len(entries) * DEV_DDE_SIZE
    data_offset = HEADER_SIZE + table_size
    table = bytearray()
    payload = bytearray()
    for addr, profile, name, data in entries:
        off = data_offset + len(payload)
        table += dde(addr=addr, profile=profile, profile_name=name,
                     data=data, data_offset=off, bus=bus, chip_id=0x1852)
        payload += data

    header = struct.pack('<I24s16s4sIIIIIIII',
                         ACF_FILE_ID, b'MRR-W29-AW88262', b'Huawei',
                         bytes((1, 0, 0, 0)), 0, table_size, len(entries),
                         HEADER_SIZE, HDR_VERSION, 0, 0, 0)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(header + table + payload)
    manifest = {
        'format': 'Awinic ACF v1 register-only bridge',
        'bus': bus,
        'chip_id': '0x1852',
        'entries': len(entries),
        'scenes': scenes,
        'source_xml': {
            str(xml_dir / f'aw88262_{i}_configs.xml'):
            hashlib.sha256((xml_dir / f'aw88262_{i}_configs.xml').read_bytes()).hexdigest()
            for i in range(4)
        },
        'output_sha256': hashlib.sha256(output.read_bytes()).hexdigest(),
        'limitations': [
            'register/value pairs only; no DSP, calibration, monitor, or SmartPAkit XML semantics',
            'mask and delay tuple fields are not represented in ACF raw-register sections',
            'must be validated by aw882xx_dev_parse_acf and hardware readback before flashing',
        ],
    }
    output.with_suffix('.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(f'wrote {output} ({output.stat().st_size} bytes, '
          f'{len(entries)} entries, bus {bus})')


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument('--xml-dir', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--bus', type=int, default=3)
    args = parser.parse_args()
    build(args.xml_dir, args.output, args.bus)


if __name__ == '__main__':
    main()
