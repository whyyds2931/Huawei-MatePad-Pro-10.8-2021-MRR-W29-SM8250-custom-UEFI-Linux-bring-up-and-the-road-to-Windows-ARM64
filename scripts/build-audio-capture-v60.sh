#!/usr/bin/env bash
# Build-only v60 recovery-safe DT/kernel candidate. Never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
python3 - "$ROOT/scripts/build-audio-capture-v59.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = src.read_text()
text = text.replace('ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"',
                    f'ROOT="{root}"')
text = text.replace('DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb',
                    'DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb')
text = text.replace('mrr-w29-audio-capture-v59.fragment',
                    'mrr-w29-audio-capture-v59.fragment')
text = text.replace('validate-audio-v59.py', 'validate-audio-v60.py')
text = text.replace('candidate-v59-audio-capture', 'candidate-v60-audio-capture')
text = text.replace('0012-q6afe-mrr-preconfigured-lpass.patch',
                    '0012-q6afe-mrr-preconfigured-lpass.patch')
dst.write_text(text)
PY
bash "$TMP"
