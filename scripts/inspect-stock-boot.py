#!/usr/bin/env python3
"""Read-only inspection of the verified stock Android boot header/kernel."""
import gzip
import hashlib
import json
from pathlib import Path
import struct

root = Path(__file__).resolve().parent.parent
data = (root/'out/preflash-v2/boot.img').read_bytes()
assert hashlib.sha256(data).hexdigest() == 'fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53'
ks, ka, rs, ra, ss, sa, ta, page, version, os_version = struct.unpack_from('<10I', data, 8)
assert data[:8] == b'ANDROID!' and version == 2
kernel = data[page:page+ks]
compression = 'gzip' if kernel[:2] == b'\x1f\x8b' else 'none'
if compression == 'gzip':
    kernel = gzip.decompress(kernel)
report = dict(header_version=version, kernel_bytes=ks, kernel_address=hex(ka),
              ramdisk_bytes=rs, ramdisk_address=hex(ra), page_bytes=page,
              compression=compression, decompressed_kernel_bytes=len(kernel),
              first_64_bytes=kernel[:64].hex(), arm64_magic=kernel[56:60].hex(),
              has_mz=kernel[:2] == b'MZ')
if report['has_mz']:
    offset = struct.unpack_from('<I', kernel, 60)[0]
    report['pe_offset'] = offset
    report['pe_signature'] = kernel[offset:offset+4].hex()
print(json.dumps(report, indent=2))
(root/'out/desktop-v2/stock-boot-inspection.json').write_text(json.dumps(report, indent=2)+'\n')
