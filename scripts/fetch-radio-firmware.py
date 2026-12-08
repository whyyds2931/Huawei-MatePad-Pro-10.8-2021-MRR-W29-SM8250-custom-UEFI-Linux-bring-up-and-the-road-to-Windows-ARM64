#!/usr/bin/env python3
"""Fetch upstream QCA6390 code; board data and BT NVM come from stock images."""
import base64
import hashlib
import json
from pathlib import Path
import urllib.request

root = Path(__file__).resolve().parents[1]
out = root / 'out/radio-audio/firmware'
base = 'https://kernel.googlesource.com/pub/scm/linux/kernel/git/firmware/linux-firmware'

def read(url):
    with urllib.request.urlopen(url, timeout=45) as response:
        return response.read()

commit = json.loads(read(base + '/+/refs/heads/main?format=JSON')[5:])['commit']
files = []
for name in ('ath11k/QCA6390/hw2.0/amss.bin', 'ath11k/QCA6390/hw2.0/m3.bin',
             'ath11k/QCA6390/hw2.0/Notice.txt',
             'LICENSES/LICENSE.QualcommAtheros_ath10k', 'WHENCE'):
    url = base + '/+/' + commit + '/' + name + '?format=TEXT'
    data = base64.b64decode(read(url), validate=True)
    if not data:
        raise SystemExit('Empty download: ' + name)
    path = out / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    files.append(dict(path=name, source=url, bytes=len(data),
                      sha256=hashlib.sha256(data).hexdigest()))
    print(name, len(data), files[-1]['sha256'], flush=True)
(out.parent / 'upstream-manifest.json').write_text(
    json.dumps(dict(commit=commit, files=files), indent=2) + '\n')
