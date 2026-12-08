#!/usr/bin/env bash
# Build a v57 hardware-test package.  This script never invokes fastboot.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/candidate-v56-adsp-usb}"
CANDIDATE="${CANDIDATE_ARTIFACTS:-$ROOT/out/candidate-v57-audio-capture}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/boot-stock.img}"
OUT="${FLASH_PACKAGE_OUT:-$ROOT/out/candidate-v57-audio-capture-flash}"
WORK="${V57_INITRAMFS_WORK:-/home/whyyds/mrr-v57-audio-initramfs}"

for f in \
  "$BASE/boot-uefi-v2.img" "$BASE/initramfs.img" \
  "$CANDIDATE/Image-mrr-w29" \
  "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
  "$CANDIDATE/snd-soc-mrr-kona.ko" "$STOCK_BOOT"; do
  [[ -s "$f" ]] || { echo "error: missing artifact: $f" >&2; exit 1; }
done

rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
mkdir -p "$WORK/lib/modules" "$WORK/bin"
cp -f "$CANDIDATE/snd-soc-mrr-kona.ko" "$WORK/lib/modules/"
cp -f "$ROOT/scripts/load-kona-audio.sh" "$WORK/bin/load-kona-audio"
chmod 0755 "$WORK/bin/load-kona-audio"
cat > "$WORK/etc/mrr-v57-audio.txt" <<'EOF'
v57 audio capture candidate.  The module is intentionally not auto-loaded.
After Xfce is stable, run: /bin/load-kona-audio /run/mrr-kona-audio
EOF

cp -f "$BASE/boot-uefi-v2.img" "$OUT/boot-uefi-v2.img"
cp -f "$CANDIDATE/Image-mrr-w29" "$OUT/Image-mrr-w29"
cp -f "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
  "$OUT/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"
cp -f "$CANDIDATE/kernel.config" "$OUT/kernel.config"
cp -f "$BASE/mrr_gt7382.ko" "$OUT/mrr_gt7382.ko"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"

OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
  INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip \
  bash "$ROOT/scripts/pack-esp.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" \
  "$STOCK_BOOT" "$OUT/mrr-w29-patch-v57.img"

OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
  INITRD="$OUT/initramfs.img" bash "$ROOT/scripts/verify-payload.sh"
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v57.img \
  Image-mrr-w29 initramfs.img sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
  > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<'EOF'
v57 hardware-test candidate; no flashing performed by the build.

This package keeps the known v38/v56 UEFI and desktop initramfs path.  The
v57 kernel/DTB are paired with a composite MRR audio module placed in the
initramfs, but the module is deliberately not auto-loaded.  After the desktop
is stable, run /bin/load-kona-audio /run/mrr-kona-audio and collect the log.

The package does not format userdata and does not contain a HarmonyOS image.
EOF
echo "v57 flash candidate ready (not flashed): $OUT"
