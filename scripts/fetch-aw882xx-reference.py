#!/usr/bin/env python3
"""Fetch pinned GPL AW882xx reference sources; do not build or run them."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
from urllib.request import urlopen

repository = 'atomx-sm8350/android_driver_awinic_aw882xx'
revision = '7804b4973807c7e305e9043a78834685d891f1b1'
out = Path(__file__).resolve().parents[1]/'out/research/aw882xx-pinned'
with urlopen(f'https://api.github.com/repos/{repository}/git/trees/{revision}?recursive=1', timeout=25) as response:
    tree = json.load(response)
assert tree['sha'] == revision
files = [x for x in tree['tree'] if x['type'] == 'blob' and
         (x['path'].endswith(('.c', '.h', '.md')) or x['path'] in ('Makefile', 'Kconfig', 'LICENSE', 'COPYING'))]

def fetch(entry):
    name = entry['path']
    assert not Path(name).is_absolute() and '..' not in Path(name).parts
    with urlopen(f'https://raw.githubusercontent.com/{repository}/{revision}/{name}', timeout=25) as response:
        data = response.read()
    git_hash = hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
    assert git_hash == entry['sha'], name
    target = out/name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
    return {'path': name, 'git_blob': git_hash, 'sha256': hashlib.sha256(data).hexdigest()}

with ThreadPoolExecutor(max_workers=4) as pool:
    entries = list(pool.map(fetch, files))
(out/'SOURCE.json').write_text(json.dumps({'repository': repository, 'commit': revision, 'files': entries}, indent=2)+'\n')
print(f'Fetched and checked {len(entries)} reference source files')
