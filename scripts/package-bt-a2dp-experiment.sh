#!/usr/bin/env bash
# Package the isolated Bluetooth A2DP offload experiment.
# This never flashes or reboots the tablet and never overwrites stable-v2.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${A2DP_OUT:-$ROOT/out/bt-a2dp-experiment}"
WORK="/home/whyyds/mrr-bt-a2dp-experiment"
BASE="$ROOT/out/stable-v2-drivers"
BUILD="/home/whyyds/matepad-linux-build-gravity-v1"
SRC="/home/whyyds/matepad-linux-kernel"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"

die() { echo "error: $*" >&2; exit 1; }
for f in \
  "$BASE/recovery-stable-v2-drivers.img" \
  "$BASE/recovery_vbmeta-stable-v2-drivers-unlocked.img" \
  "$BASE/initramfs-stable-v2.img" \
  "$BUILD/arch/arm64/boot/Image" \
  "$BUILD/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb" \
  "$BUILD/sound/soc/codecs/snd-soc-spdif-tx.ko"; do
  [[ -s "$f" ]] || die "missing A2DP input: $f"
done
[[ -x "$MKIMAGE" ]] || die "missing mkimage: $MKIMAGE"
command -v cpio >/dev/null || die "cpio is required"
command -v gzip >/dev/null || die "gzip is required"

rm -rf "$WORK"
mkdir -p "$OUT" "$WORK/root/lib/modules/a2dp-experiment"
gzip -dc "$BASE/initramfs-stable-v2.img" | \
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames --quiet)
install -m 0644 "$BUILD/sound/soc/codecs/snd-soc-spdif-tx.ko" \
  "$WORK/root/lib/modules/a2dp-experiment/snd-soc-spdif-tx.ko"

# The stable initramfs has no udev/modprobe userspace.  Load only the new
# codec module; every other module and radio path remains byte-for-byte from
# stable-v2.  Failure is logged but cannot prevent the validated boot path.
sed -i '/insmod \/lib\/modules\/rtc-pm8xxx.ko/a\\  insmod /lib/modules/a2dp-experiment/snd-soc-spdif-tx.ko || echo A2DP_SPDIF_MODULE_FAIL > /run/a2dp-module.log' \
  "$WORK/root/init"

(cd "$WORK/root" && find . -print0 | sort -z | \
  cpio --null -o --format=newc --owner=0:0 2>/dev/null | gzip -n -9 > "$WORK/initramfs.img")
gzip -n -c "$BUILD/arch/arm64/boot/Image" > "$WORK/Image.gz"
cat > "$WORK/bt-a2dp.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 isolated Bluetooth A2DP DSP SLIMBUS7 experiment";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BUILD/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/bt-a2dp.its" "$WORK/bt-a2dp.fit" >/dev/null

cp -f "$BASE/recovery-stable-v2-drivers.img" "$OUT/recovery-bt-a2dp-experiment.img"
dd if="$WORK/bt-a2dp.fit" of="$OUT/recovery-bt-a2dp-experiment.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-stable-v2-drivers-unlocked.img" \
  "$OUT/recovery_vbmeta-bt-a2dp-experiment-unlocked.img"
cp -f "$BUILD/arch/arm64/boot/Image" "$OUT/Image-mrr-w29-bt-a2dp"
cp -f "$BUILD/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb" \
  "$OUT/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb"
cp -f "$WORK/initramfs.img" "$OUT/initramfs-bt-a2dp.img"
sha256sum "$OUT"/* > "$OUT/SHA256SUMS"
cat > "$OUT/STATUS.txt" <<EOF
Isolated Bluetooth A2DP DSP offload experiment.
Baseline: stable-v2-drivers recovery/vbmeta and radio/sensor/audio initramfs.
New built-in path: MultiMedia4 -> SLIMBUS_7_RX (AFE 0x400e).
New module: snd-soc-spdif-tx.ko, loaded explicitly by init.
New DTB: sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb.
This package has not been flashed or rebooted.
Rollback: flash the preserved stable-v2 recovery and vbmeta pair.
EOF
echo "A2DP experiment ready: $OUT"
ls -lh "$OUT"
