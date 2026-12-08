#!/usr/bin/env python3
"""Validate and stage MRR Qualcomm MDT bundles; never substitute another board."""
import argparse
import json
from pathlib import Path
import shutil
from validate_qcom_firmware import validate, sha256

ap = argparse.ArgumentParser(description=__doc__)
ap.add_argument('destination', type=Path)
ap.add_argument('source', type=Path)
ap.add_argument('--bundles', nargs='+', default=['adsp', 'cdsp', 'slpi', 'venus', 'a650_zap'])
args = ap.parse_args()
board = args.destination / 'qcom/sm8250/huawei/mrr-w29'
pending = []
checks = []
for name in args.bundles:
    matches = list(args.source.rglob(name + '.mdt'))
    if len(matches) != 1:
        raise SystemExit(f'Expected exactly one {name}.mdt, found {len(matches)}')
    mdt = matches[0]
    elf = mdt.with_suffix('.elf')
    checks.append(validate(mdt, elf if elf.exists() else None))
    pending.append((mdt, board / mdt.name))
    for item in checks[-1]['segments']:
        if item['size']:
            p = mdt.with_suffix(f".b{item['index']:02d}")
            pending.append((p, board / p.name))
    if name == 'a650_zap':
        for fn in ('a650_gmu.bin', 'a650_sqe.fw'):
            p = mdt.parent / fn
            if not p.is_file() or p.stat().st_size < 16:
                raise SystemExit(f'Missing/empty GPU firmware: {p}')
            pending.append((p, args.destination / 'qcom' / fn))
for src, dst in pending:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.resolve() != dst.resolve():
        shutil.copyfile(src, dst)
    if sha256(src) != sha256(dst):
        raise SystemExit(f'Copy verification failed: {dst}')
report = dict(bundles=checks, files=[dict(source=str(s), path=str(d.relative_to(args.destination)),
              bytes=d.stat().st_size, sha256=sha256(d)) for s,d in pending])
board.mkdir(parents=True, exist_ok=True)
(board / ('STAGED-' + '-'.join(args.bundles) + '.json')).write_text(json.dumps(report, indent=2) + '\n')
print(f'Staged {len(pending)} validated files in {args.destination}')
