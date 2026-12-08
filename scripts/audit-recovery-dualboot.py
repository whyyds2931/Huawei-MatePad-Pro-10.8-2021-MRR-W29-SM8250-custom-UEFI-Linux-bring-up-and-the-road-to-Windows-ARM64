#!/usr/bin/env python3
"""Read-only audit for the MRR-W29 recovery/U-Boot dual-boot inputs.

This script never talks to fastboot/EDL and never writes an image.  It is meant
to catch the two dangerous mistakes from the SimpleInit experiment: using the
wrong recovery geometry and mixing a recovery image with an unrelated vbmeta.
"""

from __future__ import annotations

import argparse
import hashlib
import pathlib
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET


ANDROID_MAGIC = b"ANDROID!"
SECTOR = 4096


def sha256(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def boot_header(path: pathlib.Path) -> dict[str, int]:
    with path.open("rb") as f:
        raw = f.read(1660)
    if len(raw) < 44 or raw[:8] != ANDROID_MAGIC:
        raise ValueError(f"{path} is not an Android boot image")
    # Android boot header v2 fields used by the MRR recovery image.  The
    # second value is kernel *address*, so do not label it as ramdisk size.
    kernel, _kernel_addr, ramdisk, _ramdisk_addr = struct.unpack_from("<4I", raw, 8)
    second = struct.unpack_from("<I", raw, 24)[0]
    page = struct.unpack_from("<I", raw, 36)[0]
    header_version = struct.unpack_from("<I", raw, 40)[0]
    # Header v2 stores dtb_size after the cmdline, recovery_dtbo fields and
    # boot_header_size.  It is optional for this audit, so leave it as zero;
    # unpack_bootimg remains the authoritative detailed parser.
    dtb = 0
    return {
        "kernel_size": kernel,
        "ramdisk_size": ramdisk,
        "second_size": second,
        "page_size": page,
        "header_version": header_version,
        "dtb_size": dtb,
    }


def partition_rows(rawprograms: list[pathlib.Path]) -> dict[str, tuple[int, int, int]]:
    rows: dict[str, tuple[int, int, int]] = {}
    for rawprogram in rawprograms:
        root = ET.parse(rawprogram).getroot()
        for node in root.findall("program"):
            label = node.attrib.get("label")
            if not label:
                continue
            # QFIL leaves the backup-GPT location symbolic; it is not a usable
            # geometry row for this audit.
            try:
                start = int(node.attrib["start_sector"])
                count = int(node.attrib["num_partition_sectors"])
                physical = int(node.attrib.get("physical_partition_number", "0"))
            except (KeyError, ValueError):
                continue
            rows[label] = (start, count, physical)
    return rows


def avb_info(avbtool: pathlib.Path, image: pathlib.Path) -> str:
    proc = subprocess.run(
        [sys.executable, str(avbtool), "info_image", "--image", str(image)],
        text=True,
        capture_output=True,
        check=False,
    )
    if proc.returncode:
        return f"avbtool failed: {proc.stderr.strip()}"
    lines = []
    for line in proc.stdout.splitlines():
        if any(key in line for key in ("Algorithm:", "Flags:", "Image size:", "Partition Name:", "Rollback Index Location:")):
            lines.append(line.strip())
    return " | ".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--recovery", type=pathlib.Path, required=True)
    ap.add_argument("--recovery-vbmeta", type=pathlib.Path, required=True)
    ap.add_argument("--rawprogram", type=pathlib.Path, action="append", required=True)
    ap.add_argument("--avbtool", type=pathlib.Path)
    args = ap.parse_args()

    for path in (args.recovery, args.recovery_vbmeta, *args.rawprogram):
        if not path.is_file():
            ap.error(f"missing input: {path}")

    rows = partition_rows(args.rawprogram)
    print("MRR-W29 recovery dual-boot audit (read-only)")
    print("No fastboot, EDL, partition write, or image mutation is performed.")
    for label in ("misc", "reserved3", "recovery", "recovery_vbmeta", "boot", "patch"):
        if label in rows:
            start, count, physical = rows[label]
            print(f"partition {label}: physical={physical} start={start} sectors={count} bytes={count * SECTOR}")
        else:
            print(f"partition {label}: MISSING from rawprogram")

    header = boot_header(args.recovery)
    print(f"recovery size: {args.recovery.stat().st_size} sha256={sha256(args.recovery)}")
    print("recovery header:", " ".join(f"{k}={v}" for k, v in header.items()))
    if args.recovery.stat().st_size != 24576 * SECTOR:
        print("ERROR: recovery is not the MRR 96 MiB partition size")
    if header["header_version"] != 2 or header["page_size"] != 4096:
        print("ERROR: recovery header does not match the known MRR v2/4096 geometry")

    print(f"recovery_vbmeta size: {args.recovery_vbmeta.stat().st_size} sha256={sha256(args.recovery_vbmeta)}")
    if args.avbtool:
        print("recovery_vbmeta AVB:", avb_info(args.avbtool, args.recovery_vbmeta))

    required = {
        "misc": (9480, 512, 0),
        "reserved3": (88320, 6144, 0),
        "recovery": (146688, 24576, 0),
        "recovery_vbmeta": (187392, 256, 0),
        "patch": (188928, 65536, 0),
        "boot": (67334, 24576, 4),
    }
    for label, expected in required.items():
        if rows.get(label) != expected:
            print(f"ERROR: {label} geometry {rows.get(label)} != expected {expected}")

    print("Next gate: read the same three partitions from the current tablet before repacking.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

