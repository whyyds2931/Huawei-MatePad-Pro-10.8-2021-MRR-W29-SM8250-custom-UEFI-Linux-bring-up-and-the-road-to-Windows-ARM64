#!/usr/bin/env python3
"""Pack UEFI using current stock v2 boot metadata and its ABL-facing DTBs.

The Linux DTB is loaded separately from the ESP by SimpleInit. It must not
replace the Qualcomm/Huawei DTBs consumed by ABL before UEFI starts.
"""
import gzip
import hashlib
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def pack(stock_path, shim_path, fd_path, mkbootimg_path, output_path):
    stock_path, shim_path, fd_path, mkbootimg_path, output_path = map(
        Path, (stock_path, shim_path, fd_path, mkbootimg_path, output_path))
    stock = stock_path.read_bytes()
    if len(stock) != 96 * 1024 * 1024 or stock[:8] != b"ANDROID!":
        raise ValueError("expected a complete stock boot readback")
    ks, ka, rs, ra, ss, sa, ta, page, version, os_version = struct.unpack_from('<10I', stock, 8)
    recovery_size, recovery_offset, header_size, dtb_size, dtb_address = struct.unpack_from('<IQIIQ', stock, 1632)
    if version != 2 or header_size != 1660 or page not in (2048, 4096) or ss or recovery_size:
        raise ValueError("unsupported stock boot layout; do not guess offsets")
    align = lambda n: (n + page - 1) // page * page
    ramdisk_start = page + align(ks)
    dtb_start = ramdisk_start + align(rs)
    dtbs = stock[dtb_start:dtb_start + dtb_size]
    if len(dtbs) != dtb_size or dtb_size < 40 or dtbs[:4] != b'\xd0\x0d\xfe\xed':
        raise ValueError("invalid stock DTB section")
    payload = gzip.compress(shim_path.read_bytes() + fd_path.read_bytes(), compresslevel=9, mtime=0)
    if len(payload) > 6110000:
        raise ValueError(f"UEFI kernel payload exceeds documented ABL budget: {len(payload)}")
    release = os_version >> 11
    patch = os_version & 2047
    os_string = f'{release >> 14}.{(release >> 7) & 127}.{release & 127}'
    patch_string = f'{2000 + (patch >> 4):04d}-{patch & 15:02d}'
    command_line = (stock[64:576] + stock[608:1632]).split(b'\0', 1)[0].decode('ascii')
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output_path.parent) as directory:
        work = Path(directory)
        (work / 'kernel.gz').write_bytes(payload)
        (work / 'ramdisk').write_bytes(stock[ramdisk_start:ramdisk_start + rs])
        (work / 'dtbs').write_bytes(dtbs)
        args = [sys.executable, str(mkbootimg_path), '--kernel', str(work / 'kernel.gz'),
                '--ramdisk', str(work / 'ramdisk'), '--dtb', str(work / 'dtbs'),
                '--header_version', '2', '--pagesize', str(page), '--base', '0',
                '--kernel_offset', hex(ka), '--ramdisk_offset', hex(ra),
                '--tags_offset', hex(ta), '--dtb_offset', hex(dtb_address),
                '--os_version', os_string, '--os_patch_level', patch_string,
                '--cmdline', command_line, '--board', stock[48:64].split(b'\0', 1)[0].decode('ascii'),
                '-o', str(work / 'boot.img')]
        subprocess.run(args, check=True)
        result = (work / 'boot.img').read_bytes()
        new_dtb_start = page + align(len(payload)) + align(rs)
        if result[new_dtb_start:new_dtb_start + dtb_size] != dtbs:
            raise ValueError("stock DTBs changed while packaging")
        (work / 'boot.img').replace(output_path)
    manifest = dict(header_version=2, kernel_size=len(payload),
                    stock_sha256=hashlib.sha256(stock).hexdigest(),
                    stock_dtbs_sha256=hashlib.sha256(dtbs).hexdigest(),
                    boot_sha256=hashlib.sha256(result).hexdigest(),
                    os_version=os_string, os_patch_level=patch_string,
                    hardware_validated=False)
    output_path.with_suffix('.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print(json.dumps(manifest, indent=2))


if __name__ == '__main__':
    pack(*sys.argv[1:])
