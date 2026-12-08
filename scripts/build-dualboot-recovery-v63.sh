#!/usr/bin/env bash
# Build-only recovery FIT: v59 kernel/DTB + stable initramfs.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dualboot-mrr-w29-v63"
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
text = text.replace('out/dualboot-mrr-w29"', 'out/dualboot-mrr-w29-v63"')
text = text.replace('$root/out/stable-v1/Image-mrr-w29.gz',
                    '$root/out/candidate-v59-audio-capture-flash/Image-mrr-w29.gz')
text = text.replace('$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb',
                    '$root/out/candidate-v59-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb')
dst.write_text(text)
PY
bash "$TMP"
cat > "$OUT/V63-STATUS.txt" <<'EOF'
Recovery FIT v63 (build only; not flashed).

Uses the v59 kernel with built-in SM8250 LPASS-LPI pinctrl and the v59 audio
DTB, while retaining the known stable-v1 initramfs. This fixes the v62
SoundWire deferred probe caused by the missing pinctrl module.
EOF
echo "built recovery FIT v63: $OUT"
