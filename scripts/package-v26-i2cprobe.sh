#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="arch-disp-v26-i2cprobe"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="$ROOT/out/kernel-v90-primary/arch/arm64/boot/Image"
RAMDISK="/home/whyyds/v26-initramfs.img"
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
  description = "MRR-W29 $PKG_NAME (kernel/audio = v102 untouched; DT without QUP ICC, i2c2 enabled, ktz8866 disabled; GENI I2C module loaded at boot; paired rt8555 diag)";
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
cp -f "$DTB" "$OUT/v26-speaker.dtb"
cp -f "$RAMDISK" "$OUT/v26-initramfs.img"
cp -f /home/whyyds/mrr-rt8555-v26/mrr_rt8555.ko "$OUT/mrr_rt8555-v26.ko"
cp -f /home/whyyds/v26-root/bin/mrr-start-backlight "$OUT/mrr-start-backlight-v26"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: verification bundle, kernel untouched (v102 Image, byte-identical).

- Image: $PKG_NAME inherits the v102 Image filesystem audio config unchanged (sha matches out/kernel-v90-primary). No kernel rebuild.
- DTB: v102 speaker.dtb + 4 surgical edits (see make_v26_dts.py): i2c@988000 and i2c@a8c000 lose interconnects/interconnect-names (CONFIG_INTERCONNECT_QCOM_SM8250 is not set, so geni_icc_get() forever -EPROBE_DEFER); i2c@988000 becomes okay at 400kHz; ktz8866 backlight@11 gets status=disabled while keeping phandle 0xe9 (panel's backlight=<0xe9> stays valid); both qup i2c pin groups 2mA/no-bias -> 8mA/pull-up.
- ramdisk: v102 rootfs, mrr_backlight_bus.ko removed, mrr_rt8555.ko rebuilt against this exact Image (vermagic 7.2.0+ SMP preempt mod_unload aarch64, CONFIG_MODVERSIONS off), mrr-start-backlight now insmods i2c-qcom-geni.ko first, waits up to 30s for i2c-11 + i2c-2, then insmods the paired rt8555 driver and logs to /run/backlight-start.log.
- Expected on boot: /sys/class/backlight/mrr_rt8555_diag exists; brightness reads back 74; serial shows 'MRR paired backlight ready'.
- If not: serial shows either 'geni insmod failed', 'adapters present' without sysfs device, or the timeout line; /run/i2c-devices.txt lists what actually probed.

  kernel  Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)
  dtb     v26-speaker.dtb  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk v26-initramfs.img  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  module  mrr_rt8555-v26.ko  $(sha256sum /home/whyyds/mrr-rt8555-v26/mrr_rt8555.ko | cut -d' ' -f1)
  fit     $fit_size bytes at offset $FIT_OFFSET

Rollback: out/v102-speaker-fixed/recovery-v102-speaker-fixed.img (last known good display+audio), or vault v17.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 v26-speaker.dtb v26-initramfs.img mrr_rt8555-v26.ko > SHA256SUMS )
echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
