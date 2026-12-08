#!/usr/bin/env python3
raise SystemExit('Retired patch desktop prototype; use the large-image storage plan instead.')
import hashlib
import json
from pathlib import Path
import sys
from desktop_layout import *
from pack_patch import digest_region

source, output = map(Path, sys.argv[1:])
total = source.stat().st_size
head, gap, tail = split_sizes(total)
with source.open('rb') as stream:
    if stream.read(6) != b'\xfd7zXZ\x00':
        raise SystemExit('expected xz desktop archive')
    stream.seek(0)
    digest = digest_region(stream, total)
output.mkdir(parents=True, exist_ok=True)
with source.open('rb') as stream:
    (output / 'rootfs.head').write_bytes(stream.read(head))
layout = dict(rootfs_bytes=total, rootfs_sha256=digest, head_bytes=head,
              gap_offset=GAP_OFFSET, gap_bytes=gap, tail_offset=TAIL_OFFSET,
              tail_bytes=tail, home_offset=HOME_OFFSET, home_bytes=HOME_BYTES,
              home_uuid=HOME_UUID)
(output / 'desktop-layout.json').write_text(json.dumps(layout, indent=2)+'\n')
(output / 'desktop-layout.sh').write_text('\n'.join(
    f'{key.upper()}={value}' for key, value in layout.items())+'\n')
print(json.dumps(layout, indent=2))
