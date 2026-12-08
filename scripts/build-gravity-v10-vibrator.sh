#!/usr/bin/env bash
# Build-only v10: gravity-v9 baseline plus the stock GPIO vibrator module/DTB.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v9"
OUT="$ROOT/out/gravity-v10-vibrator"
KBUILD="$ROOT/out/vibrator-v1-kbuild"
DTB="$KBUILD/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"
MODULE="$KBUILD/drivers/leds/leds-qpnp-vibrator-gpio.ko"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v10.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

for f in "$BASE/recovery-gravity-v9.img" \
         "$BASE/recovery_vbmeta-gravity-v9-unlocked.img" \
         "$BASE/Image-mrr-w29" "$BASE/initramfs-gravity-v9.img" \
         "$DTB" "$MODULE"; do
	test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
command -v cpio >/dev/null
command -v gzip >/dev/null
test -x "$MKIMAGE"

mkdir -p "$OUT" "$WORK/root"
gzip -dc "$BASE/initramfs-gravity-v9.img" | \
	(cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -Dm0644 "$MODULE" "$WORK/root/lib/modules/v90/leds-qpnp-vibrator-gpio.ko"

# Keep v9's manual audio loading sequence and add one independent vibrator load.
sed -i '/^echo '\''v90 audio module closure loaded'\''/i load leds-qpnp-vibrator-gpio.ko || exit 1' \
	"$WORK/root/bin/load-v90-audio"

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-gravity-v10-vibrator.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v10-vibrator.gz"
cat > "$WORK/linux-gravity-v10-vibrator.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v10 GPIO vibrator";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v10-vibrator.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v10-vibrator.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v10-vibrator.its" "$WORK/linux-gravity-v10-vibrator.fit" >/dev/null

cp -f "$BASE/recovery-gravity-v9.img" "$OUT/recovery-gravity-v10-vibrator.img"
dd if="$WORK/linux-gravity-v10-vibrator.fit" of="$OUT/recovery-gravity-v10-vibrator.img" \
	bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v9-unlocked.img" \
	"$OUT/recovery_vbmeta-gravity-v10-vibrator-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$DTB" "$OUT/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"
cp -f "$WORK/initramfs-gravity-v10-vibrator.img" "$OUT/"
cp -f "$MODULE" "$OUT/leds-qpnp-vibrator-gpio.ko"
(cd "$OUT" && sha256sum recovery-gravity-v10-vibrator.img \
	recovery_vbmeta-gravity-v10-vibrator-unlocked.img Image-mrr-w29 \
	sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb \
	initramfs-gravity-v10-vibrator.img leds-qpnp-vibrator-gpio.ko > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v10-vibrator is an independent, not-yet-flashed build.
Baseline: gravity-v9 byte-for-byte Image/audio/sensor registry.
Added: stock W29 qcom,qpnp-vibrator-gpio LED driver, GPIO72 pinctrl DTB,
and one load line in load-v90-audio. No audio, microphone, SmartPA, q6routing
or gravity parameters changed. v9 remains the rollback version.
EOF
echo "built $OUT"
