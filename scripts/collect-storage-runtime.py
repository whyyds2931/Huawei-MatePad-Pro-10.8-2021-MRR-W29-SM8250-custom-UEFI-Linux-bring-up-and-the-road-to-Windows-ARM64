#!/usr/bin/env python3
"""On the tablet, collect read-only ELF dependencies for the isolated RAM tools."""
from pathlib import Path
import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile

output = Path(sys.argv[1])
if output.exists():
    raise SystemExit('Refusing to overwrite a runtime archive')
programs = ['/usr/bin/resize2fs', '/usr/bin/umount', '/usr/lib/systemd/systemd-shutdown']
roots = programs + ['/usr/lib/libmount.so.1']
files = {}
for name in roots:
    p = Path(name)
    files['opt/mrr-tools/' + ('bin/' if name in programs else 'lib/') + p.name] = p.resolve()
    listing = subprocess.check_output(['ldd', name], text=True)
    for dep in re.findall(r'(/[^\s()]+)', listing):
        path = Path(dep)
        if path.is_file():
            key = 'opt/mrr-tools/lib/' + path.name
            if key in files and files[key].read_bytes() != path.read_bytes():
                raise SystemExit('Dependency basename collision: ' + key)
            files[key] = path.resolve()
manifest = {}
with tarfile.open(output, 'w:gz') as tar:
    for name, source in sorted(files.items()):
        data = source.read_bytes()
        if data[:4] != b'\x7fELF' or data[4:6] != b'\x02\x01' or data[18:20] != b'\xb7\x00':
            raise SystemExit('Not an AArch64 ELF: ' + str(source))
        info = tarfile.TarInfo(name)
        info.size = len(data)
        info.mode = 0o755
        tar.addfile(info, io.BytesIO(data))
        manifest[name] = {'source':str(source), 'sha256':hashlib.sha256(data).hexdigest(), 'size':len(data)}
    data = (json.dumps(manifest, indent=2) + '\n').encode()
    info = tarfile.TarInfo('runtime-manifest.json')
    info.size = len(data)
    info.mode = 0o644
    tar.addfile(info, io.BytesIO(data))
print(json.dumps({'archive':str(output), 'bytes':output.stat().st_size, 'members':len(files)}))
