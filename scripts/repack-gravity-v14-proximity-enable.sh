#!/usr/bin/env bash
# Sensor-only experiment: inherit v13 and clear the explicit QRD
# unsupported_proximity flag.  Image, DTB, audio and all physical sensor
# registry entries remain unchanged.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v13-sensors-qrd"
OUT="$ROOT/out/gravity-v14-proximity-enable"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v14.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

for f in "$BASE/recovery-gravity-v13-sensors-qrd.img" \
         "$BASE/recovery_vbmeta-gravity-v13-sensors-qrd-unlocked.img" \
         "$BASE/Image-mrr-w29" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
         "$BASE/initramfs-gravity-v13-sensors-qrd.img"; do
  test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT" "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v13-sensors-qrd.img" |
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)

for rel in vendor/etc/sensors/config/kona_sns_motion.json \
           odm/etc/sensors/config/kona_sns_motion.json \
           usr/share/qcom/sm8250/huawei/mrr-w29/sensors/config/kona_sns_motion.json; do
  file="$WORK/root/$rel"
  test -f "$file" || { echo "missing sensor config: $rel" >&2; exit 1; }
  grep -Fq '"unsupported_proximity": { "type": "int", "ver": "0", "data": "1" }' "$file" || {
    echo "unexpected $rel; refusing non-single-variable edit" >&2; exit 1;
  }
  sed -i 's/"unsupported_proximity": { "type": "int", "ver": "0", "data": "1" }/"unsupported_proximity": { "type": "int", "ver": "0", "data": "0" }/' "$file"
  grep -Fq '"unsupported_proximity": { "type": "int", "ver": "0", "data": "0" }' "$file" || exit 1
done

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null |
  gzip -9 > "$WORK/initramfs-gravity-v14-proximity-enable.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v14-proximity-enable.gz"
cat > "$WORK/linux-gravity-v14-proximity-enable.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v14 proximity capability experiment";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v14-proximity-enable.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v14-proximity-enable.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v14-proximity-enable.its" "$WORK/linux-gravity-v14-proximity-enable.fit" >/dev/null
cp -f "$BASE/recovery-gravity-v13-sensors-qrd.img" "$OUT/recovery-gravity-v14-proximity-enable.img"
dd if="$WORK/linux-gravity-v14-proximity-enable.fit" of="$OUT/recovery-gravity-v14-proximity-enable.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v13-sensors-qrd-unlocked.img" "$OUT/recovery_vbmeta-gravity-v14-proximity-enable-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v14-proximity-enable.img" "$OUT/"
(cd "$OUT" && sha256sum recovery-gravity-v14-proximity-enable.img recovery_vbmeta-gravity-v14-proximity-enable-unlocked.img Image-mrr-w29 sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb initramfs-gravity-v14-proximity-enable.img > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v14-proximity-enable is a sensor-only repack of v13.
Single change: vendor/ and odm/ kona_sns_motion.json set
unsupported_proximity from 1 to 0. Image, DTB, hw_platform=QRD, ALS,
gravity, audio, microphone, SmartPA/TDM and vibrator content are unchanged.
This candidate is not flashed. v13 remains the known-good rollback.
EOF
echo "built $OUT"
