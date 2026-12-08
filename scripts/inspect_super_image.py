#!/usr/bin/env python3
"""Inspect/extract Android dynamic partitions from a Huawei super.img.

Huawei's QFIL readback is a raw super partition with the LP geometry at
sector 8 and metadata at sector 24.  This utility deliberately only copies
logical partition extents; it never writes a device or modifies the source.
The resulting files are normally EROFS and need an EROFS reader to inspect.
"""
from __future__ import annotations

import argparse
import struct
from dataclasses import dataclass
from pathlib import Path

SECTOR = 512
GEOMETRY_OFFSET = 4096
METADATA_OFFSET = 12288
LP_GEOMETRY_MAGIC = 0x616C4467
LP_METADATA_MAGIC = 0x414C5030


@dataclass
class Extent:
    sectors: int
    target_type: int
    target_data: int
    target_source: int


@dataclass
class Partition:
    name: str
    first_extent: int
    extent_count: int


def u32(data: bytes, off: int) -> int:
    return struct.unpack_from("<I", data, off)[0]


def cstring(data: bytes) -> str:
    return data.split(b"\0", 1)[0].decode("utf-8", "replace")


def parse(path: Path) -> tuple[list[Partition], list[Extent]]:
    with path.open("rb") as f:
        f.seek(GEOMETRY_OFFSET)
        geometry = f.read(56)
        if u32(geometry, 0) != LP_GEOMETRY_MAGIC:
            raise ValueError("LP geometry magic not found at offset 4096")
        if u32(geometry, 4) < 52:
            raise ValueError("unsupported LP geometry size")
        f.seek(METADATA_OFFSET)
        header = f.read(128)
        if u32(header, 0) != LP_METADATA_MAGIC:
            raise ValueError("LP metadata magic not found at offset 12288")

        # The Huawei image uses the current header layout: the 32-byte table
        # checksum sits between tables_size and the table offsets.
        partitions_offset = u32(header, 80)
        partitions_count = u32(header, 84)
        partitions_entry_size = u32(header, 88)
        extents_offset = u32(header, 92)
        extents_count = u32(header, 96)
        extents_entry_size = u32(header, 100)
        if partitions_entry_size < 52 or extents_entry_size < 24:
            raise ValueError("unsupported LP table entry size")

        table_base = METADATA_OFFSET + u32(header, 8)
        partitions: list[Partition] = []
        f.seek(table_base + partitions_offset)
        for _ in range(partitions_count):
            entry = f.read(partitions_entry_size)
            name = cstring(entry[:36])
            _, first_extent, extent_count, _ = struct.unpack_from("<4I", entry, 36)
            partitions.append(Partition(name, first_extent, extent_count))

        extents: list[Extent] = []
        f.seek(table_base + extents_offset)
        for _ in range(extents_count):
            entry = f.read(extents_entry_size)
            sectors, target_type, target_data, target_source = struct.unpack_from(
                "<QIQI", entry, 0
            )
            extents.append(Extent(sectors, target_type, target_data, target_source))
        return partitions, extents


def copy_partition(src: Path, dst: Path, part: Partition, extents: list[Extent]) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    with src.open("rb", buffering=0) as fin, dst.open("wb", buffering=0) as fout:
        for index in range(part.first_extent, part.first_extent + part.extent_count):
            extent = extents[index]
            if extent.target_type != 0:
                raise ValueError(
                    f"{part.name}: unsupported non-linear extent type {extent.target_type}"
                )
            fin.seek(extent.target_data * SECTOR)
            remaining = extent.sectors * SECTOR
            while remaining:
                block = fin.read(min(8 * 1024 * 1024, remaining))
                if not block:
                    raise ValueError(f"short read while extracting {part.name}")
                fout.write(block)
                remaining -= len(block)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("super_img", type=Path)
    ap.add_argument("--list", action="store_true", help="list logical partitions")
    ap.add_argument("--extract", metavar="NAME", help="extract one partition")
    ap.add_argument("--output", type=Path, help="output file for --extract")
    args = ap.parse_args()

    partitions, extents = parse(args.super_img)
    if args.list or not args.extract:
        for part in partitions:
            size = sum(
                extents[i].sectors
                for i in range(part.first_extent, part.first_extent + part.extent_count)
            ) * SECTOR
            print(f"{part.name}\t{size}\textents={part.extent_count}")
    if args.extract:
        part = next((p for p in partitions if p.name == args.extract), None)
        if part is None:
            raise SystemExit(f"partition not found: {args.extract}")
        output = args.output or Path(f"{args.extract}.img")
        copy_partition(args.super_img, output, part, extents)
        print(f"extracted {args.extract} -> {output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
