#!/usr/bin/env bash
# Build the MRR-W29 "backlight unbind" flash bundle.
#
# This replaces ONLY the kernel Image of the flashed-and-verified arch-disp-v17
# payload with the newly built kernel whose panel driver no longer calls
# drm_panel_of_backlight(). Ramdisk, DTB, the stock ANDROID! header and the
# UEFI/ESP stage (first 32 MiB of the recovery partition) stay byte-identical,
# so the boot chain that already works is untouched.
#
# Run inside WSL (Linux tools + mkimage are required):
#   scripts/package-backlight-fix.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="${PKG_NAME:-arch-disp-v24-sleepfix}"
BASE="$ROOT/out/arch-flash-arch-disp-v17"
OUT="$ROOT/out/arch-flash-$PKG_NAME"
NEW_IMAGE="${NEW_IMAGE:-/home/whyyds/mrr-backlight-build/arch/arm64/boot/Image}"
RAMDISK="$BASE/initramfs-arch-v6.img"
DTB="${DTB:-/home/whyyds/mrr-backlight-build/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29.dtb}"
RECOVERY_BASE="$BASE/recovery-arch-disp-v17.img"
VBMETA_BASE="$BASE/recovery_vbmeta-arch-disp-v17-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
FIT_OFFSET=33554432       # 32 MiB: where the disp-v17 payload keeps its FIT
RECOVERY_SIZE=100663296   # 96 MiB partition
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-backlight.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "error: $*" >&2; exit 1; }
for f in "$NEW_IMAGE" "$RAMDISK" "$DTB" "$RECOVERY_BASE" "$VBMETA_BASE"; do
  [ -s "$f" ] || die "missing input: $f"
done
[ -x "$MKIMAGE" ] || die "mkimage missing: $MKIMAGE"
if [ -e "$OUT" ]; then die "refusing to overwrite $OUT"; fi
command -v gzip >/dev/null || die "gzip is required"

mkdir -p "$OUT"

echo '== inputs =='
printf '  kernel    %s\n' "$(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)"
printf '  ramdisk   %s\n' "$(sha256sum "$RAMDISK" | cut -d' ' -f1)"
printf '  dtb       %s\n' "$(sha256sum "$DTB" | cut -d' ' -f1)"

gzip -n -c "$NEW_IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $PKG_NAME (kernel: panel DPMS display-off/sleep-in, paired wake, backlight re-bind)";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$RAMDISK"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/$PKG_NAME.its" "$WORK/fit.img" >/dev/null
fit_size=$(stat -c%s "$WORK/fit.img")
capacity=$((RECOVERY_SIZE - FIT_OFFSET))
[ "$fit_size" -le "$capacity" ] ||
  die "FIT is $fit_size bytes, does not fit the $capacity-byte window"

# Rebuild the image from parts: first 32 MiB verbatim from the verified payload,
# then the new FIT, then zero padding. Never patch in place.
head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"

head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$WORK/head-base"
head -c "$FIT_OFFSET" "$OUT/recovery-$PKG_NAME.img" > "$WORK/head-out"
cmp -s "$WORK/head-base" "$WORK/head-out" ||
  die 'the first 32 MiB changed; stock header / UEFI stage must stay byte-identical'

# Unlocked vbmeta is reused verbatim (AVB disabled).
cp -f "$VBMETA_BASE" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp -f "$NEW_IMAGE" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/$(basename "$DTB")"
cp -f "$RAMDISK" "$OUT/$(basename "$RAMDISK")"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"
cp -f "$WORK/$PKG_NAME.its" "$OUT/fit-$PKG_NAME.its"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: kernel-only rebuild of arch-disp-v17.

Changes versus arch-disp-v17 (targets sleep-death / blank-screen / power key):
1. panel-auo-otm1901a.c now performs a real DPMS-off: set_display_off (0x28)
   then enter_sleep_mode (0x10) on both DSI links, instead of the previous
   empty disable(). enable() keeps the matching sleep-out (0x11) +
   display-on (0x29), so the DDIC state machine stays paired across DPMS
   transitions. This fixes the "backlight lit but no picture" blank and the
   unreliable wake (sleep-death).
2. The panel driver again binds the external backlight via
   devm_of_find_backlight() (DTS panel node already has
   backlight = <&backlight>). drm_panel_disable() now power-downs the RT8555
   (backlight_get_brightness()==0 -> rt8555_power(false)); drm_panel_enable()
   unblanks it. DPMS-off therefore turns the LED driver off as well.
3. unprepare() still keeps vddio/reset up (the DDIC has no full DCS init and
   is handed over initialised by ABL), so prepare/enable remain safe.

Companion rootfs config (not in this image):
  config/desktop/powermanagementprofilesrc-mrr: powerButtonAction=6
  (TurnOffScreen) so a short PMIC power-key press blanks through DPMS;
  sleep/hibernate/suspend targets stay disabled (99-mrr-logind.conf keeps
  HandlePowerKey=ignore so logind does not double-handle the key).

Ramdisk, stock ANDROID! header and the UEFI/ESP stage are byte-identical to
arch-disp-v17. DTB rebuilt from the same tree (still rt8555 @ 0x31).

  kernel    Image-mrr-w29  $(sha256sum "$NEW_IMAGE" | cut -d' ' -f1)
  dtb       $(basename "$DTB")  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk   $(basename "$RAMDISK")  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  fit       $fit_size bytes at offset $FIT_OFFSET

Rollback: reflash recovery-arch-disp-v17.img (+ its vbmeta) from
out/arch-flash-arch-disp-v17, or the last working v23-audio2 bundle.
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 "$(basename "$DTB")" "$(basename "$RAMDISK")" > SHA256SUMS )

echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
