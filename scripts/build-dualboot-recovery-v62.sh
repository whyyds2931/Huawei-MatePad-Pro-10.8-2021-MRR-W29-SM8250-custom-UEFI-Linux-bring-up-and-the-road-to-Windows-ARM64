#!/usr/bin/env bash
# Build-only recovery FIT using stable kernel/initramfs plus the audio-enabled
# v59 DTB. This is the controlled probe-vs-baseline comparison.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dualboot-mrr-w29-v62"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
mkdir -p "$OUT"
cp -f "$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin" "$OUT/u-boot-mrr-w29.bin"
python3 - "$ROOT/scripts/build-dualboot-recovery-mrr-w29.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = src.read_text()
text = text.replace('root=$(cd "$(dirname "$0")/.." && pwd)', f'root="{root}"')
text = text.replace('out/dualboot-mrr-w29"', 'out/dualboot-mrr-w29-v62"')
text = text.replace('$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb',
                    '$root/out/candidate-v59-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb')
dst.write_text(text)
PY
bash "$TMP"
cat > "$OUT/V62-STATUS.txt" <<'EOF'
Recovery FIT v62 (build only; not flashed).

Uses the stable recovery kernel/initramfs and the v59 audio-enabled DTB. This
is a controlled comparison against v61 to identify whether the early RCU stall
comes from the audio DT graph.
EOF
echo "built recovery FIT v62: $OUT"
