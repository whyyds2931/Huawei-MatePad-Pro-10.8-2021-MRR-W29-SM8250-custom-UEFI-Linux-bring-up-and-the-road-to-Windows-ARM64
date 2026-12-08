#!/usr/bin/env bash
# Combine the v25 A650 GPU kernel/DTB/firmware with the v37 userdata-safe
# desktop. The real userdata remains protected by the v37 RO+OverlayFS path.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/candidate-v37-userdata-fallback"
GPU="$ROOT/out/candidate-v25-gpu-wc"
SHIM="$ROOT/out/gpu-damage-shim/libmrr-simpledrm-atomic.so"
GPU_USERSPACE=/home/whyyds/mrr-gpu-userspace/usr/lib/dri
WORK=/home/whyyds/mrr-gpu-userdata-fallback-initramfs-v1
OUT="$ROOT/out/candidate-v38-gpu-userdata-fallback"
test ! -e "$WORK"
test -s "$BASE/initramfs.img" -a -s "$GPU/Image-mrr-w29" -a -s "$GPU/sm8250-huawei-mrr-w29-bringup.dtb"
test -s "$SHIM"
test -f "$GPU_USERSPACE/pl111_dri.so" -a -f "$GPU_USERSPACE/libdril_dri.so"
rm -rf "$OUT"
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)

# v25 firmware is the already validated MRR-W29 A650 bundle.
rm -rf "$WORK/lib/firmware"
mkdir -p "$WORK/lib/firmware"
tmp_gpu=/tmp/mrr-v25-gpu-initramfs
rm -rf "$tmp_gpu"
mkdir -p "$tmp_gpu"
(cd "$tmp_gpu" && gzip -dc "$GPU/initramfs.img" | cpio -idmu --quiet)
cp -a "$tmp_gpu/lib/firmware/." "$WORK/lib/firmware/"
cp "$SHIM" "$WORK/lib/mrr-simpledrm-atomic.so"
chmod 0644 "$WORK/lib/mrr-simpledrm-atomic.so"
# Keep only the DRI loader modules in initramfs; the larger Mesa/GBM/Xorg
# libraries already live in the desktop image.  Symlinks are preserved so
# pl111_dri.so and msm_dri.so resolve to the same libdril_dri.so.
mkdir -p "$WORK/lib/mrr-gpu-userspace/usr/lib"
cp -a "$GPU_USERSPACE" "$WORK/lib/mrr-gpu-userspace/usr/lib/dri"
# Ensure the candidate contains the current GPU startup helper, including the
# regular-file target required by BusyBox mount --bind.
cp "$ROOT/scripts/start-desktop-ram.sh" "$WORK/bin/mrr-start-desktop"
chmod 0755 "$WORK/bin/mrr-start-desktop"

# Switch only the persistent desktop renderer; the mount helper stays the
# v37 RO+OverlayFS version, so GPU testing cannot write Android userdata.
python3 - "$WORK/bin/mrr-start-persistent" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()
old = 'MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image /bin/mrr-start-desktop'
new = 'MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image MRR_DESKTOP_RENDERER=gpu-full MRR_GPU_SHIM=/lib/mrr-simpledrm-atomic.so MRR_GPU_DRI=/lib/mrr-gpu-userspace/usr/lib/dri /bin/mrr-start-desktop'
if s.count(old) != 1:
    raise SystemExit('unexpected persistent-desktop startup command')
p.write_text(s.replace(old, new))
PY

cp "$GPU/Image-mrr-w29" "$OUT/"
cp "$GPU/sm8250-huawei-mrr-w29-bringup.dtb" "$OUT/"
cp "$BASE/mrr_gt7382.ko" "$OUT/"
cp "$GPU/boot-uefi-v2.img" "$OUT/"
cp "$GPU/kernel.config" "$OUT/"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"

OUT="$OUT" bash "$ROOT/scripts/pack-esp.sh"
# Add the v25 separate-GPU kernel command-line switch.
conf=$(mktemp -u)
mcopy -i "$OUT/mrr-w29-esp.img" ::/simpleinit.uefi.conf "$conf"
sed -i 's/consoleblank=0 panic=0/consoleblank=0 msm.separate_gpu_kms=1 panic=0/' "$conf"
mcopy -o -i "$OUT/mrr-w29-esp.img" "$conf" ::/simpleinit.uefi.conf
rm -f "$conf"
OUT="$OUT" INITRD="$OUT/initramfs.img" bash "$ROOT/scripts/verify-payload.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$ROOT/out/preflash-v2/boot.img" "$OUT/mrr-w29-patch-v2.img"
sha256sum "$OUT"/boot-uefi-v2.img "$OUT"/mrr-w29-patch-v2.img "$OUT"/Image-mrr-w29 "$OUT"/initramfs.img "$OUT"/sm8250-huawei-mrr-w29-bringup.dtb > "$OUT/SHA256SUMS"
echo "Candidate v38 GPU+userdata fallback prepared: $OUT"
