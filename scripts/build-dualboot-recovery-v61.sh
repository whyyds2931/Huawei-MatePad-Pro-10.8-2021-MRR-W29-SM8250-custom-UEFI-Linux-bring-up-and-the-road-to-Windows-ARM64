#!/usr/bin/env bash
# Build-only recovery FIT using the known stable kernel/initramfs and the
# v60 audio-disabled DTB. Never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dualboot-mrr-w29-v61"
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
text = text.replace('out/dualboot-mrr-w29"', 'out/dualboot-mrr-w29-v61"')
text = text.replace('$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb',
                    '$root/out/candidate-v60-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb')
dst.write_text(text)
PY
bash "$TMP"
cat > "$OUT/V61-STATUS.txt" <<'EOF'
Recovery FIT v61 (build only; not flashed).

Uses the previously stable recovery FIT kernel/initramfs and only changes the
DTB to the v60 audio-disabled graph. This isolates the v59/v60 early RCU stall
from the hardware audio graph and keeps boot, patch and userdata untouched.
EOF
echo "built recovery FIT v61: $OUT"
