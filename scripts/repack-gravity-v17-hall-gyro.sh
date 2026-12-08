#!/usr/bin/env bash
# v17: keep v16 intact and replace only the SSC client with gyro streaming.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v16-pmic-hid-modules"
OUT="${OUT:-$ROOT/out/gravity-v17-hall-gyro}"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v17.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "error: $*" >&2; exit 1; }
for f in \
  "$BASE/recovery-gravity-v16-pmic-hid-modules.img" \
  "$BASE/recovery_vbmeta-gravity-v16-pmic-hid-modules-unlocked.img" \
  "$BASE/Image-mrr-w29" \
  "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
  "$BASE/initramfs-gravity-v16-pmic-hid-modules.img"; do
  test -s "$f" || die "missing artifact: $f"
done
command -v cpio >/dev/null || die "cpio is required"
command -v gzip >/dev/null || die "gzip is required"
command -v "${CROSS_COMPILE}gcc" >/dev/null || die "AArch64 cross compiler required"
test -x "$MKIMAGE" || die "mkimage missing: $MKIMAGE"
test ! -e "$OUT" || die "refusing to overwrite $OUT"

mkdir -p "$OUT" "$WORK/root"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/mrr-ssc-gravity.c" -o "$WORK/mrr-ssc-gravity"
file "$WORK/mrr-ssc-gravity" | grep -F 'ARM aarch64' >/dev/null || die "wrong client architecture"

gzip -dc "$BASE/initramfs-gravity-v16-pmic-hid-modules.img" | \
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -m 0755 "$WORK/mrr-ssc-gravity" "$WORK/root/bin/mrr-ssc-gravity"

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null |
  gzip -9 > "$WORK/initramfs-gravity-v17-hall-gyro.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v17-hall-gyro.gz"
cat > "$WORK/linux-gravity-v17-hall-gyro.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v17 hall baseline and gyro stream";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v17-hall-gyro.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v17-hall-gyro.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v17-hall-gyro.its" "$WORK/linux-gravity-v17-hall-gyro.fit" >/dev/null

cp -f "$BASE/recovery-gravity-v16-pmic-hid-modules.img" "$OUT/recovery-gravity-v17-hall-gyro.img"
dd if="$WORK/linux-gravity-v17-hall-gyro.fit" of="$OUT/recovery-gravity-v17-hall-gyro.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v16-pmic-hid-modules-unlocked.img" \
  "$OUT/recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v17-hall-gyro.img" "$OUT/"
cp -f "$WORK/mrr-ssc-gravity" "$OUT/mrr-ssc-gravity"
(cd "$OUT" && sha256sum recovery-gravity-v17-hall-gyro.img \
  recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img Image-mrr-w29 \
  sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb \
  initramfs-gravity-v17-hall-gyro.img mrr-ssc-gravity > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v17-hall-gyro is an independent repack of v16.
Only /bin/mrr-ssc-gravity changed: existing Hall GPIO110 gpio-keys and gravity
paths are untouched; the known gyro SUID is now enabled at 25 Hz and exposed
as mrr-ssc-gyroscope ABS_RX/ABS_RY/ABS_RZ in milli-rad/s.
Image, DTB, audio, microphone, speaker, PMIC and HID modules are unchanged.
v16 remains the rollback/current baseline; this candidate is not flashed.
EOF
echo "built $OUT"
