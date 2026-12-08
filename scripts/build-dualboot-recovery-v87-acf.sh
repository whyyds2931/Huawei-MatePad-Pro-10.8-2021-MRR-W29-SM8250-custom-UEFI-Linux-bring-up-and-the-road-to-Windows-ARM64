#!/usr/bin/env bash
# Build-only v87 speaker candidate: v86 kernel/DTB plus an XML-derived ACF.
# This script never flashes a device and leaves out/stable-v1 untouched.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ACF="$ROOT/out/radio-audio/stock-aw88262/aw882xx_acf.bin"
XML="$ROOT/out/radio-audio/stock-aw88262"
BASE="$ROOT/out/stable-v1/initramfs.img"
OUT="$ROOT/out/candidate-v87-acf"
WORK="/home/whyyds/mrr-v87-acf-initramfs"

test -s "$BASE" || { echo "missing baseline initramfs: $BASE" >&2; exit 1; }
python3 "$ROOT/scripts/generate-aw882xx-acf.py" \
  --xml-dir "$XML" --output "$ACF" --bus 3

# Unpack/repack only a disposable copy.  The v84/v86 baseline remains the
# rollback image and is never modified in place.
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$BASE" | cpio -idmu --quiet)
mkdir -p "$WORK/lib/firmware"
cp -f "$ACF" "$WORK/lib/firmware/aw882xx_acf.bin"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) \
  | gzip -n -9 > "$OUT/initramfs.img"

# Reuse the audited v86 FIT construction, changing only the package label and
# selecting the derived ramdisk through the explicit environment override.
tmp="$(mktemp "$ROOT/scripts/.v87-acf-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed -e 's/dualboot-mrr-w29-v86/dualboot-mrr-w29-v87-acf/g' \
    -e 's/V86-STATUS/V87-ACF-STATUS/g' \
    -e 's/v86/v87-acf/g' \
    "$ROOT/scripts/build-dualboot-recovery-v86.sh" > "$tmp"
STABLE_INITRAMFS_ROOT="$OUT" bash "$tmp"

pkg="$ROOT/out/dualboot-mrr-w29-v87-acf"
cp -f "$ACF" "$pkg/aw882xx_acf.bin"
printf 'AW882xx ACF: %s\n' "$(sha256sum "$ACF" | awk '{print $1}')" \
  >> "$pkg/DUALBOOT-MANIFEST.txt"
cat > "$pkg/V87-ACF-STATUS.txt" <<'EOF'
v87-acf build only; NOT flashed.

The ramdisk is a disposable copy of stable-v1 with
/lib/firmware/aw882xx_acf.bin generated from the four stock AW88262 XML
register scenes.  It is register-only: DSP, calibration, monitor and
SmartPAkit userspace semantics are not represented.  Validate kernel logs and
I2C register readback before considering any flash.
EOF
echo "built recovery FIT v87-acf: $pkg"
