#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="${PKG_NAME:-arch-disp-v25-audio}"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="${NEW_IMAGE:-/home/whyyds/mrr-backlight-build/arch/arm64/boot/Image}"
RAMDISK="${RAMDISK:-$ROOT/out/v102-speaker-fixed/work/initramfs-v102.img}"
DTB="${DTB:-/home/whyyds/mrr-backlight-build/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29.dtb}"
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
if [ -e "$OUT" ]; then echo "refusing to overwrite $OUT" >&2; exit 1; fi
mkdir -p "$OUT"

gzip -n -c "$NEW_IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $PKG_NAME (audio QCOM modules + AW882xx ACF, panel DPMS sleep, rt8555)";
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
cp -f "$DTB" "$OUT/$(basename "$DTB")"
cp -f "$RAMDISK" "$OUT/$(basename "$RAMDISK")"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: kernel-only rebuild of arch-disp-v17 + v102 audio initramfs.

- Image: v90 audio .config (CONFIG_SND_SOC_QCOM=m, QCOM_COMMON/SDW/SM8250/MRR_KONA/WCD938X/LPASS_*_MACRO=m) + CONFIG_BACKLIGHT_RT8555=y + panel DPMS sleep (display-off/sleep-in paired with sleep-out/display-on) from current source tree.
- ramdisk: v102 initramfs (q6afe/q6asm/q6routing/q6adm/q6core/mrr-kona/wcd938x .ko + snd-soc-aw882xx.ko + aw882xx_acf.bin).
- DTB: rt8555 @0x31 + PRIMARY_TDM_RX_0/TERTIARY_TDM_RX_0 + pri_mi2s_active (GPIO139=MI2S0 data0, untouched).
- Do NOT change pri_mi2s_active/data0-pins (that was the GPIO139 watchdog reboot bug).

  kernel  Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)
  dtb     $(basename "$DTB")  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk $(basename "$RAMDISK")  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  fit     $fit_size bytes at offset $FIT_OFFSET

Rollback: recovery-arch-disp-v17.img, or out/arch-flash-arch-disp-v23-audio2.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 "$(basename "$DTB")" "$(basename "$RAMDISK")" > SHA256SUMS )
echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
