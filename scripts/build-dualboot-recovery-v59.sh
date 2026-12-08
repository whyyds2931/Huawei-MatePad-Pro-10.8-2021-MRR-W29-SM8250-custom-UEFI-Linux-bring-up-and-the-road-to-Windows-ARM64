#!/usr/bin/env bash
# Build-only recovery-U-Boot FIT carrying the v59 audio candidate.
# This does not flash boot, patch, userdata, recovery or recovery_vbmeta.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/dualboot-mrr-w29-v59"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
mkdir -p "$OUT"
cp -f "$ROOT/out/dualboot-mrr-w29/u-boot-mrr-w29.bin" "$OUT/u-boot-mrr-w29.bin"

# Reuse the audited recovery packer, changing only its output directory and
# the FIT payload.  The stock recovery image, U-Boot and geometry remain the
# same as the previously validated recovery-U-Boot build.
python3 - "$ROOT/scripts/build-dualboot-recovery-mrr-w29.sh" "$TMP" "$ROOT" <<'PY'
from pathlib import Path
import sys
src, dst, root = map(Path, sys.argv[1:])
text = src.read_text()
text = text.replace('root=$(cd "$(dirname "$0")/.." && pwd)',
                    f'root="{root}"')
text = text.replace('out/dualboot-mrr-w29"', 'out/dualboot-mrr-w29-v59"')
text = text.replace('$root/out/stable-v1/Image-mrr-w29.gz',
                    '$root/out/candidate-v59-audio-capture-flash/Image-mrr-w29.gz')
text = text.replace('$root/out/stable-v1/initramfs.img',
                    '$root/out/candidate-v59-audio-capture-flash/initramfs.img')
text = text.replace('$root/out/stable-v1/sm8250-huawei-mrr-w29-radios.dtb',
                    '$root/out/candidate-v59-audio-capture-flash/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb')
dst.write_text(text)
PY
bash "$TMP"
cat > "$OUT/V59-STATUS.txt" <<'EOF'
Recovery-U-Boot v59 FIT candidate (build only; not flashed).

This package is for the active boot path on this device:
recovery -> U-Boot -> recovery FIT -> Linux. It carries the v59 Image,
MRR-W29 capture DTB and initramfs/module. It does not use the boot or patch
partitions and does not touch userdata or HarmonyOS.
EOF
echo "built recovery-U-Boot v59 candidate: $OUT"
