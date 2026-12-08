#!/usr/bin/env bash
# Sensor-only experiment: inherit v12 and change only the HFS platform token.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v12-vibrator-loaderfix"
OUT="$ROOT/out/gravity-v13-sensors-qrd"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v13.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
for f in "$BASE/recovery-gravity-v12-vibrator-loaderfix.img" \
         "$BASE/recovery_vbmeta-gravity-v12-vibrator-loaderfix-unlocked.img" \
         "$BASE/Image-mrr-w29" "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
         "$BASE/initramfs-gravity-v12-vibrator-loaderfix.img"; do
  test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT" "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v12-vibrator-loaderfix.img" | (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
PLAT="$WORK/root/usr/share/qcom/sm8250/huawei/mrr-w29/socinfo/hw_platform"
test -f "$PLAT" || { echo "missing HFS platform token" >&2; exit 1; }
printf 'QRD\n' > "$PLAT"
grep -qx 'QRD' "$PLAT"
(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-gravity-v13-sensors-qrd.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v13-sensors-qrd.gz"
cat > "$WORK/linux-gravity-v13-sensors-qrd.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v13 sensor platform token experiment";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v13-sensors-qrd.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v13-sensors-qrd.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v13-sensors-qrd.its" "$WORK/linux-gravity-v13-sensors-qrd.fit" >/dev/null
cp -f "$BASE/recovery-gravity-v12-vibrator-loaderfix.img" "$OUT/recovery-gravity-v13-sensors-qrd.img"
dd if="$WORK/linux-gravity-v13-sensors-qrd.fit" of="$OUT/recovery-gravity-v13-sensors-qrd.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v12-vibrator-loaderfix-unlocked.img" "$OUT/recovery_vbmeta-gravity-v13-sensors-qrd-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v13-sensors-qrd.img" "$OUT/"
(cd "$OUT" && sha256sum recovery-gravity-v13-sensors-qrd.img recovery_vbmeta-gravity-v13-sensors-qrd-unlocked.img Image-mrr-w29 sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb initramfs-gravity-v13-sensors-qrd.img > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v13-sensors-qrd is a single-variable sensor experiment based on v12.
Only HFS socinfo/hw_platform changed from MTP to QRD so the extracted QRD-only
ALS/proximity registry configs can be considered by SLPI. Kernel Image, DTB,
audio, microphone, SmartPA, TDM, vibrator and BMI160 gravity content are unchanged.
This candidate is not flashed.
EOF
echo "built $OUT"
