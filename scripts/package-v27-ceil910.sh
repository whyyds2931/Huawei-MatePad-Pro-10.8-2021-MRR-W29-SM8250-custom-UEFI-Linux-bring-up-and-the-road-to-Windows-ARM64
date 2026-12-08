#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="arch-disp-v27-ceil910"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="$ROOT/out/kernel-v90-primary/arch/arm64/boot/Image"
RAMDISK="/home/whyyds/v27-initramfs.img"
DTB="/home/whyyds/v26-speaker.dtb"
MODULE="/home/whyyds/mrr-rt8555-v27/mrr_rt8555.ko"
RECOVERY_BASE="$BASE/recovery-arch-disp-v17.img"
VBMETA_BASE="$BASE/recovery_vbmeta-arch-disp-v17-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
FIT_OFFSET=33554432
RECOVERY_SIZE=100663296
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for f in "$NEW_IMAGE" "$RAMDISK" "$DTB" "$MODULE" "$RECOVERY_BASE" "$VBMETA_BASE"; do
  [ -s "$f" ] || { echo "missing $f" >&2; exit 1; }
done
[ -x "$MKIMAGE" ] || { echo "mkimage missing $MKIMAGE" >&2; exit 1; }
[ -e "$OUT" ] && { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT"

gzip -n -c "$NEW_IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $PKG_NAME (v26 i2cprobe recipe + rt8555 ceiling 910 via brightness_limit, boot state still 74)";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$RAMDISK"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/$PKG_NAME.its" "$WORK/fit.img" >/dev/null
fit_size=$(stat -c%s "$WORK/fit.img")
capacity=$((RECOVERY_SIZE - FIT_OFFSET))
[ "$fit_size" -le "$capacity" ] || { echo "FIT $fit_size > $capacity" >&2; exit 1; }

head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"
head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$WORK/head-base"
head -c "$FIT_OFFSET" "$OUT/recovery-$PKG_NAME.img" > "$WORK/head-out"
cmp -s "$WORK/head-base" "$WORK/head-out" || { echo "first 32MiB changed" >&2; exit 1; }

cp -f "$VBMETA_BASE" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp -f "$NEW_IMAGE" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/v27-speaker.dtb"
cp -f "$RAMDISK" "$OUT/v27-initramfs.img"
cp -f "$MODULE" "$OUT/mrr_rt8555-v27.ko"
cp -f /home/whyyds/v27-root/bin/mrr-start-backlight "$OUT/mrr-start-backlight-v27"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: v26 recipe unchanged, only the rt8555 brightness ceiling moved from 74 to 910.

- kernel  Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)   (v102, unchanged, not rebuilt)
- dtb     v27-speaker.dtb  $(sha256sum "$DTB" | cut -d' ' -f1)   (identical to v26, ICC stripped)
- ramdisk v27-initramfs.img  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
- module  mrr_rt8555-v27.ko  $(sha256sum "$MODULE" | cut -d' ' -f1)
  brightness_limit defaults to 910 (module param, 0444); boot brightness stays 74 because
  properties.brightness = the firmware level, so registration does not jump to max.
- fit     $fit_size bytes at offset $FIT_OFFSET

Verification already done on v26: mrr_rt8555_diag registered, i2c-11/i2c-2 up, 74->37->74 read back,
user saw the panel dim. This bundle only widens max_brightness to 910.

Rollback: out/arch-flash-arch-disp-v26-i2cprobe, or out/v102-speaker-fixed.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 v27-speaker.dtb v27-initramfs.img mrr_rt8555-v27.ko > SHA256SUMS )
echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
