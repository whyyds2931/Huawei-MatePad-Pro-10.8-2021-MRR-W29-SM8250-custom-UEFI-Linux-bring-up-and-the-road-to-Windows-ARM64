#!/usr/bin/env python3
"""WSL: extract MRR Awinic parameter XMLs from the supplied stock super image.

Reads only; outputs are reference material, never applied to amplifiers here.
"""
import hashlib
import json
from pathlib import Path
import subprocess
from inspect_super_image import parse, SECTOR

repo = Path(__file__).resolve().parents[1]
image = repo/'QCTool_ParReadback_2026.01.23_17.07.43.369 (2)/images/super.img'
parts, extents = parse(image)
part = next(p for p in parts if p.name == 'odm')
assert part.extent_count == 1
extent = extents[part.first_extent]
assert extent.target_type == 0
offset = extent.target_data * SECTOR
out = repo/'out/radio-audio/stock-aw88262'
out.mkdir(exist_ok=True)
files = [f'aw88262_{i}_configs.xml' for i in range(4)]
files += ['mrr_chip_model.xml', 'mrr_common_smartpa_algo.xml', 'mrr_user_defined_scene.xml']
manifest = {'source': str(image), 'partition': 'odm', 'offset': offset, 'files': []}
for name in files:
    source = '/etc/audio/awinic/'+name
    result = subprocess.run([str(repo/'out/build-tools/dump.erofs'), f'--offset={offset}',
                             f'--path={source}', '--cat', str(image)], check=True, capture_output=True)
    (out/name).write_bytes(result.stdout)
    manifest['files'].append({'path': source, 'bytes': len(result.stdout),
                              'sha256': hashlib.sha256(result.stdout).hexdigest()})
(out/'SOURCE.json').write_text(json.dumps(manifest, indent=2)+'\n')
print(json.dumps(manifest, indent=2))
