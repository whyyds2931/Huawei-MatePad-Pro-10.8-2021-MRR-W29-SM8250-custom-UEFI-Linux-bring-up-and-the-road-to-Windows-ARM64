#!/usr/bin/env bash
# Sensor registry experiment: enable the stock RPR0521RS optical
# ALS/proximity entry for the device's observed QRD/subtype-0 identity.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v14-proximity-enable"
OUT="$ROOT/out/gravity-v15-rpr0521rs-qrd"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v15.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
for f in "$BASE/recovery-gravity-v14-proximity-enable.img" \
         "$BASE/recovery_vbmeta-gravity-v14-proximity-enable-unlocked.img" \
         "$BASE/Image-mrr-w29" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
         "$BASE/initramfs-gravity-v14-proximity-enable.img"; do
  test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT" "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v14-proximity-enable.img" |
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)

for rel in vendor/etc/sensors/config/sxr2130_trinity_rpr0521rs_0.json \
           odm/etc/sensors/config/sxr2130_trinity_rpr0521rs_0.json \
           usr/share/qcom/sm8250/huawei/mrr-w29/sensors/config/sxr2130_trinity_rpr0521rs_0.json; do
  file="$WORK/root/$rel"
  test -f "$file" || { echo "missing sensor config: $rel" >&2; exit 1; }
  grep -Fq '"hw_platform": ["MTP"]' "$file" || { echo "unexpected platform in $rel" >&2; exit 1; }
  grep -Fq '"platform_subtype_id":["1"]' "$file" || { echo "unexpected subtype in $rel" >&2; exit 1; }
  sed -i 's/"hw_platform": \["MTP"\]/"hw_platform": ["QRD"]/' "$file"
  sed -i 's/"platform_subtype_id":\["1"\]/"platform_subtype_id":["0"]/' "$file"
  grep -Fq '"hw_platform": ["QRD"]' "$file"
  grep -Fq '"platform_subtype_id":["0"]' "$file"
done

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null |
  gzip -9 > "$WORK/initramfs-gravity-v15-rpr0521rs-qrd.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v15-rpr0521rs-qrd.gz"
cat > "$WORK/linux-gravity-v15-rpr0521rs-qrd.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v15 RPR0521RS QRD registry experiment";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v15-rpr0521rs-qrd.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v15-rpr0521rs-qrd.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v15-rpr0521rs-qrd.its" "$WORK/linux-gravity-v15-rpr0521rs-qrd.fit" >/dev/null
cp -f "$BASE/recovery-gravity-v14-proximity-enable.img" "$OUT/recovery-gravity-v15-rpr0521rs-qrd.img"
dd if="$WORK/linux-gravity-v15-rpr0521rs-qrd.fit" of="$OUT/recovery-gravity-v15-rpr0521rs-qrd.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v14-proximity-enable-unlocked.img" "$OUT/recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v15-rpr0521rs-qrd.img" "$OUT/"
(cd "$OUT" && sha256sum recovery-gravity-v15-rpr0521rs-qrd.img recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img Image-mrr-w29 sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb initramfs-gravity-v15-rpr0521rs-qrd.img > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v15-rpr0521rs-qrd is based on v14 and adds one board-selection
experiment: the three stock trinity_rpr0521rs_0 registry copies are adapted
from MTP/subtype-1 to QRD/subtype-0, matching observed device socinfo
(platform_version=65536 remains unchanged). RPR0521RS bus/address/IRQ and
calibration are unchanged. Image, DTB, ALS, gravity, audio, microphone,
speaker, SmartPA/TDM, vibrator and v14 unsupported_proximity=0 are unchanged.
This candidate is not flashed. v14 and v13 remain available for rollback.
EOF
echo "built $OUT"
