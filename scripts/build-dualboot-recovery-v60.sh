#!/usr/bin/env bash
# Build-only recovery-U-Boot FIT carrying the v60 recovery-safe DTB.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
python3 - "$ROOT/scripts/build-dualboot-recovery-v59.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = src.read_text()
text = text.replace('ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"',
                    f'ROOT="{root}"')
text = text.replace('dualboot-mrr-w29-v59', 'dualboot-mrr-w29-v60')
text = text.replace('candidate-v59-audio-capture-flash', 'candidate-v60-audio-capture-flash')
text = text.replace('sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb',
                    'sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb')
text = text.replace('recovery-U-Boot v59', 'recovery-U-Boot v60')
dst.write_text(text)
PY
bash "$TMP"
