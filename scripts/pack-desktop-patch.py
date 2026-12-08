#!/usr/bin/env python3
"""Offline only; copy a validated v2 image, fill its three unused regions."""
raise SystemExit('Retired patch desktop prototype; candidate-v14 must not be flashed.')
import hashlib
import json
from pathlib import Path
import shutil
import struct
import sys
import tempfile
import uuid
from desktop_layout import *
from pack_patch import MARKER, STOCK_OFFSET, STOCK_BYTES, PATCH_BYTES, ESP_BYTES, digest_region

base, archive, home, output = map(Path, sys.argv[1:])
if output.resolve() in {p.resolve() for p in (base, archive, home)}:
    raise SystemExit('output must not overwrite any input')
head, gap, tail = split_sizes(archive.stat().st_size)
manifest = json.loads(base.with_suffix('.json').read_text())
if base.stat().st_size != PATCH_BYTES or home.stat().st_size != HOME_BYTES:
    raise SystemExit('incorrect image sizes')
with base.open('rb') as stream:
    stream.seek(STOCK_OFFSET)
    if stream.read(len(MARKER)) != MARKER or digest_region(stream, STOCK_BYTES) != manifest['stock_sha256']:
        raise SystemExit('stock backup mismatch')
    stream.seek(0)
    if digest_region(stream, ESP_BYTES) != manifest['esp_sha256']:
        raise SystemExit('ESP mismatch')
    for offset, size in ((HOME_OFFSET, HOME_BYTES), (GAP_OFFSET, GAP_BYTES), (TAIL_OFFSET, TAIL_BYTES)):
        stream.seek(offset)
        while size:
            data = stream.read(min(size, MIB))
            if not data or any(data):
                raise SystemExit('extension region is not empty; refusing to overwrite existing data')
            size -= len(data)
with home.open('rb') as stream:
    stream.seek(1024)
    sb = stream.read(1024)
if (sb[56:58] != b'\x53\xef' or sb[104:120] != uuid.UUID(HOME_UUID).bytes or
    sb[120:128] != b'MRR_HOME' or struct.unpack_from('<I', sb, 4)[0] != HOME_BYTES//4096 or
    struct.unpack_from('<I', sb, 24)[0] != 2):
    raise SystemExit('invalid home filesystem identity or geometry')
with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as temporary:
    tmp = Path(temporary.name)
try:
    shutil.copyfile(base, tmp)
    with tmp.open('r+b') as image, archive.open('rb') as rootfs, home.open('rb') as source:
        image.seek(HOME_OFFSET)
        shutil.copyfileobj(source, image)
        rootfs.seek(head)
        for offset, size in ((GAP_OFFSET, gap), (TAIL_OFFSET, tail)):
            image.seek(offset)
            data = rootfs.read(size)
            if len(data) != size:
                raise SystemExit('truncated desktop archive')
            image.write(data)
        image.flush()
        for offset, size, expected in ((0, ESP_BYTES, manifest['esp_sha256']),
                                      (STOCK_OFFSET+len(MARKER), STOCK_BYTES, manifest['stock_sha256'])):
            image.seek(offset)
            if digest_region(image, size) != expected:
                raise SystemExit('protected region changed')
    tmp.replace(output)
finally:
    tmp.unlink(missing_ok=True)
with output.open('rb') as stream:
    manifest['patch_sha256'] = digest_region(stream, PATCH_BYTES)
manifest['desktop_extension'] = dict(home_offset=HOME_OFFSET, home_bytes=HOME_BYTES,
    home_uuid=HOME_UUID, gap_offset=GAP_OFFSET, gap_bytes=gap,
    tail_offset=TAIL_OFFSET, tail_bytes=tail, rootfs_bytes=archive.stat().st_size)
output.with_suffix('.json').write_text(json.dumps(manifest, indent=2)+'\n')
print('Desktop extension packed; original boot backup and ESP unchanged:', output)
