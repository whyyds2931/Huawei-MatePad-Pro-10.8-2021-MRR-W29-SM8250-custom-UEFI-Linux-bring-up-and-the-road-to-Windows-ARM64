#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="arch-disp-v28-ceil910-desktop"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="$ROOT/out/kernel-v90-primary/arch/arm64/boot/Image"
RAMDISK="/home/whyyds/v28-initramfs.img"
DTB="/home/whyyds/v26-speaker.dtb"
RECOVERY_BASE="$BASE/recovery-arch-disp-v17.img"
VBMETA_BASE="$BASE/recovery_vbmeta-arch-disp-v17-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
FIT_OFFSET=33554432
RECOVERY_SIZE=100663296
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for f in "$NEW_IMAGE" "$RAMDISK" "$DTB" "$RECOVERY_BASE" "$VBMETA_BASE"; do
  [ -s "$f" ] || { echo "missing $f" >&2; exit 1; }
done
[ -x "$MKIMAGE" ] || { echo "mkimage missing $MKIMAGE" >&2; exit 1; }
[ -e "$OUT" ] && { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT"

gzip -n -c "$NEW_IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $PKG_NAME (v26 i2cprobe DT + rt8555 ceiling 910 + desktop modules rebuilt for 7.2.0+)";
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
cp -f "$DTB" "$OUT/v28-speaker.dtb"
cp -f "$RAMDISK" "$OUT/v28-initramfs.img"
cp -f /home/whyyds/mrr-rt8555-v27/mrr_rt8555.ko "$OUT/mrr_rt8555-v27-ceil910.ko"
cp -f /home/whyyds/mrr-gt7382-72/mrr_gt7382.ko "$OUT/mrr_gt7382-72.ko"
cp -f /home/whyyds/mrr-f2fs-userdata-r3/f2fs_mrr_userdata.ko "$OUT/f2fs_mrr_userdata-72.ko"
cp -f /home/whyyds/mrr-f2fs-ro-r3/f2fs_mrr_ro.ko "$OUT/f2fs_mrr_ro-72.ko"
cp -f /home/whyyds/matepad-linux-kernel/fs/overlayfs/overlay.ko "$OUT/overlay-72.ko"
cp -f /home/whyyds/rtc-pm8xxx-ext/rtc-pm8xxx.ko "$OUT/rtc-pm8xxx-72.ko"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: single flash with both fixes.

1) backlight (v26 recipe): DT without QUP ICC, i2c2 enabled, ktz8866 disabled,
   GENI I2C module loaded at boot, paired rt8555 diag registered; v26 on-device
   proof: 74->37->74 read back, panel visibly dimmed.
2) ceiling: mrr_rt8555 brightness_limit default 910 (param, 0444). Boot level
   stays the firmware value 74 because properties.brightness = real level.
3) desktop: the five initramfs modules carried vermagic 7.2.0-g71f4068cb254-dirty
   and every insmod failed, so mrr-mount-desktop aborted before switching root.
   Rebuilt against this Image's build tree (all now 7.2.0+ SMP preempt mod_unload
   aarch64, CONFIG_MODVERSIONS off):
     mrr_gt7382 (touch), f2fs_mrr_userdata, f2fs_mrr_ro, overlay, rtc-pm8xxx
   quota_tree/quota_v2 dropped: CONFIG_QUOTA=y with QFMT_V2/QUOTA_TREE unset,
   the two .ko were never needed and their insmod lines are gone from /init.

  kernel  Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)   (v102, not rebuilt)
  dtb     v28-speaker.dtb  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk v28-initramfs.img  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  fit     $fit_size bytes at offset $FIT_OFFSET

Rollback: out/arch-flash-arch-disp-v26-i2cprobe (backlight only), out/arch-flash-arch-disp-v27-ceil910, or out/v102-speaker-fixed.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 v28-speaker.dtb v28-initramfs.img \
    mrr_rt8555-v27-ceil910.ko mrr_gt7382-72.ko f2fs_mrr_userdata-72.ko \
    f2fs_mrr_ro-72.ko overlay-72.ko rtc-pm8xxx-72.ko > SHA256SUMS )
echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
