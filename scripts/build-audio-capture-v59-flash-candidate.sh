#!/usr/bin/env bash
# Assemble a v59 hardware-test package.  This script never invokes fastboot.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/candidate-v56-adsp-usb}"
CANDIDATE="${CANDIDATE_ARTIFACTS:-$ROOT/out/candidate-v59-audio-capture}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/boot-stock.img}"
OUT="${FLASH_PACKAGE_OUT:-$ROOT/out/candidate-v59-audio-capture-flash}"
WORK="${V59_INITRAMFS_WORK:-/home/whyyds/mrr-v59-audio-initramfs}"
DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb

for f in "$BASE/boot-uefi-v2.img" "$BASE/initramfs.img" \
  "$CANDIDATE/Image-mrr-w29" "$CANDIDATE/$DTB_NAME" \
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
cat > "$WORK/etc/mrr-v59-audio.txt" <<'EOF'
v59 MRR-W29 WCD938x capture candidate. The machine module is intentionally
not auto-loaded. After the desktop is stable, run:
  /bin/load-kona-audio /run/mrr-kona-audio
Then collect /run/mrr-kona-audio/probe.log before testing capture.
EOF

cp -f "$BASE/boot-uefi-v2.img" "$OUT/boot-uefi-v2.img"
cp -f "$CANDIDATE/Image-mrr-w29" "$OUT/Image-mrr-w29"
cp -f "$CANDIDATE/$DTB_NAME" "$OUT/$DTB_NAME"
cp -f "$CANDIDATE/snd-soc-mrr-kona.ko" "$OUT/snd-soc-mrr-kona.ko"
cp -f "$CANDIDATE/kernel.config" "$OUT/kernel.config"
cp -f "$BASE/mrr_gt7382.ko" "$OUT/mrr_gt7382.ko"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"

OUT="$OUT" DTB_NAME="$DTB_NAME" INITRD="$OUT/initramfs.img" \
  KERNEL_COMPRESSION=gzip bash "$ROOT/scripts/pack-esp.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" \
  "$STOCK_BOOT" "$OUT/mrr-w29-patch-v59.img"
OUT="$OUT" DTB_NAME="$DTB_NAME" INITRD="$OUT/initramfs.img" \
  bash "$ROOT/scripts/verify-payload.sh"
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v59.img \
  Image-mrr-w29 initramfs.img "$DTB_NAME" snd-soc-mrr-kona.ko > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<'EOF'
v59 MRR-W29 audio hardware-test candidate; no flashing is performed by the
build. It keeps the v56 boot/UEFI and desktop initramfs baseline, replaces
only the Linux Image/DTB, and adds the v59 WCD938x/SoundWire machine module.
The module is opt-in so a failed audio probe cannot block the desktop.

The v59 kernel contains only the scoped LPASS preconfigured-clock/vote
compatibility. AFE parameter, port-configuration and port-start failures stay
fatal and are recorded in dmesg. The DT disables unverified SmartPA I2C buses;
this candidate is capture-only. It does not format userdata or include a
HarmonyOS image.
EOF
echo "v59 flash candidate ready (not flashed): $OUT"
