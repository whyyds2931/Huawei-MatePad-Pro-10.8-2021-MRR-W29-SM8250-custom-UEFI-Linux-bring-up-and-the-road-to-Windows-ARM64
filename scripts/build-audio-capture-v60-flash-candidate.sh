#!/usr/bin/env bash
# Assemble the v60 recovery-test payload. Never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
python3 - "$ROOT/scripts/build-audio-capture-v59-flash-candidate.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = src.read_text()
text = text.replace('ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"',
                    f'ROOT="{root}"')
text = text.replace('candidate-v59-audio-capture', 'candidate-v60-audio-capture')
text = text.replace('candidate-v59-audio-capture-flash', 'candidate-v60-audio-capture-flash')
text = text.replace('mrr-v59-audio-initramfs', 'mrr-v60-audio-initramfs')
text = text.replace('sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb',
                    'sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb')
text = text.replace('v59 MRR-W29 audio', 'v60 recovery-safe MRR-W29 audio')
dst.write_text(text)
PY
bash "$TMP"
