#!/usr/bin/env python3
"""Check the host QEMU hw_f2fs sources against the user-provided archive."""
import hashlib
import json
from pathlib import Path
import tarfile

project = Path('/mnt/h/matepad-linux')
source = Path('/home/whyyds/mrr-vendor-kernel-src/fs/hw_f2fs')
archive = project / 'MRR-W29-W39_HarmonyOS4.0.0_opensource.tar.gz'
prefix = 'Code_Opensource/kernel/fs/hw_f2fs/'
entries = {}
with tarfile.open(archive, 'r|gz') as bundle:
    for entry in bundle:
        name = entry.name.removeprefix('./')
        if not entry.isfile() or not name.startswith(prefix):
            continue
        relative = name[len(prefix):]
        expected = hashlib.sha256(bundle.extractfile(entry).read()).hexdigest()
        actual = hashlib.sha256((source / relative).read_bytes()).hexdigest()
        if actual != expected:
            raise SystemExit('Vendor filesystem source differs: ' + relative)
        entries[relative] = expected
if not entries:
    raise SystemExit('No matching sources found in archive')
output = project / 'out/desktop-v1/vendor-fs-source-verification.json'
output.write_text(json.dumps({'archive': archive.name, 'source': str(source),
                             'files': entries}, indent=2) + '\n')
print(f'PASS: {len(entries)} vendor filesystem source files match the archive exactly')
