#!/usr/bin/env bash
# Build a persistent Xfce GPU candidate from the validated v16 desktop boot.
# The shim is bind-mounted into the desktop root at runtime and is not written
# to userdata. No tablet access or flashing occurs in this script.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${GPU_BASE_CANDIDATE:-$ROOT/out/candidate-v16}"
OUT="${GPU_CANDIDATE_OUT:-$ROOT/out/candidate-v36-gpu-full}"
WORK="${GPU_INITRAMFS_WORK:-/home/whyyds/mrr-gpu-persistent-initramfs-v1}"
SHIM="$ROOT/out/gpu-damage-shim/libmrr-simpledrm-atomic.so"
[[ -f "$BASE/initramfs.img" && -f "$BASE/boot-uefi-v2.img" ]] || { echo 'v16 base missing' >&2; exit 1; }
[[ -f "$SHIM" ]] || { echo 'GPU shim missing; run build-gpu-damage-shim.sh' >&2; exit 1; }
[[ ! -e "$WORK" ]] || { echo "work directory exists: $WORK" >&2; exit 1; }
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
cp "$SHIM" "$WORK/lib/mrr-simpledrm-atomic.so"
chmod 0644 "$WORK/lib/mrr-simpledrm-atomic.so"
cp "$ROOT/scripts/start-desktop-ram.sh" "$WORK/bin/mrr-start-desktop"
cp "$ROOT/scripts/stop-desktop-session.sh" "$WORK/bin/mrr-stop-desktop"
chmod 0755 "$WORK/bin/mrr-start-desktop" "$WORK/bin/mrr-stop-desktop"
python3 - "$WORK/bin/mrr-start-persistent" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
needle = 'MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image /bin/mrr-start-desktop'
assert s.count(needle) == 1
p.write_text(s.replace(needle, 'MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image MRR_DESKTOP_RENDERER=gpu-full MRR_GPU_SHIM=/lib/mrr-simpledrm-atomic.so /bin/mrr-start-desktop'))
PY
for name in Image-mrr-w29 sm8250-huawei-mrr-w29-bringup.dtb mrr_gt7382.ko boot-uefi-v2.img kernel.config; do cp "$BASE/$name" "$OUT/"; done
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"
OUT="$OUT" bash "$ROOT/scripts/pack-esp.sh"
OUT="$OUT" bash "$ROOT/scripts/verify-payload.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$ROOT/out/preflash-v2/boot.img" "$OUT/mrr-w29-patch-v2.img"
sha256sum "$OUT/boot-uefi-v2.img" "$OUT/mrr-w29-patch-v2.img" "$OUT/Image-mrr-w29" "$OUT/initramfs.img" "$OUT/sm8250-huawei-mrr-w29-bringup.dtb" > "$OUT/SHA256SUMS"
echo "GPU persistent candidate ready: $OUT"
