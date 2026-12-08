"""Expand the verified device backup to a separate host file for inspection."""
import hashlib
import json
from pathlib import Path
import sys
import time

sys.path.insert(0, r'E:\mrr-w29-backup\tools\restore-python')
import zstandard

source = Path(r'E:\mrr-w29-backup\upload\arch-root.img.zst')
dest = Path(r'E:\mrr-w29-backup\restore-latest-20261205\arch-root-restored.img')
dest.parent.mkdir(exist_ok=True)
digest = hashlib.sha256()
total = 0
last = time.monotonic()
with source.open('rb') as src, dest.open('xb') as out:
    with zstandard.ZstdDecompressor().stream_reader(src) as reader:
        while block := reader.read(4 * 1024 * 1024):
            out.write(block)
            digest.update(block)
            total += len(block)
            if time.monotonic() - last > 20:
                print(f'Expanded {total / 1024**3:.2f} GiB', flush=True)
                last = time.monotonic()
if total != 17179869184:
    raise SystemExit(f'Unexpected image size: {total}')
result = dict(source=str(source), image=str(dest), bytes=total, sha256=digest.hexdigest())
dest.with_suffix('.json').write_text(json.dumps(result, indent=2) + '\n')
print(json.dumps(result, indent=2), flush=True)
