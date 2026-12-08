#!/usr/bin/env bash
# Repack v10 without rebuilding the kernel: fix only the vibrator module's
# vermagic and load it before the legacy audio loader's first failing module.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v10-vibrator"
OUT="$ROOT/out/gravity-v11-vibrator-modfix"
KMOD="$ROOT/out/vibrator-v1-kbuild/drivers/leds/leds-qpnp-vibrator-gpio.ko"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v11.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

for f in "$BASE/recovery-gravity-v10-vibrator.img" \
         "$BASE/recovery_vbmeta-gravity-v10-vibrator-unlocked.img" \
         "$BASE/Image-mrr-w29" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" \
         "$BASE/initramfs-gravity-v10-vibrator.img" "$KMOD"; do
	test -s "$f" || { echo "missing artifact: $f" >&2; exit 1; }
done
test ! -e "$OUT" || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT" "$WORK/root"

gzip -dc "$BASE/initramfs-gravity-v10-vibrator.img" | \
	(cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -Dm0644 "$KMOD" "$WORK/root/lib/modules/v90/leds-qpnp-vibrator-gpio.ko"

# The v10 line was after the audio closure.  Load the independent vibrator
# first so a pre-existing audio module vermagic issue cannot mask it.
sed -i '/^[[:space:]]*load leds-qpnp-vibrator-gpio\.ko/d' \
	"$WORK/root/bin/load-v90-audio"
sed -i '/^set -u/a load leds-qpnp-vibrator-gpio.ko || exit 1' \
	"$WORK/root/bin/load-v90-audio"

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-gravity-v11-vibrator-modfix.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image-gravity-v11-vibrator-modfix.gz"
cat > "$WORK/linux-gravity-v11-vibrator-modfix.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v11 vibrator module vermagic fix";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v11-vibrator-modfix.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v11-vibrator-modfix.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v11-vibrator-modfix.its" "$WORK/linux-gravity-v11-vibrator-modfix.fit" >/dev/null

cp -f "$BASE/recovery-gravity-v10-vibrator.img" "$OUT/recovery-gravity-v11-vibrator-modfix.img"
dd if="$WORK/linux-gravity-v11-vibrator-modfix.fit" of="$OUT/recovery-gravity-v11-vibrator-modfix.img" \
	bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v10-vibrator-unlocked.img" \
	"$OUT/recovery_vbmeta-gravity-v11-vibrator-modfix-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb" "$OUT/"
cp -f "$WORK/initramfs-gravity-v11-vibrator-modfix.img" "$OUT/"
cp -f "$KMOD" "$OUT/leds-qpnp-vibrator-gpio.ko"
(cd "$OUT" && sha256sum recovery-gravity-v11-vibrator-modfix.img \
	recovery_vbmeta-gravity-v11-vibrator-modfix-unlocked.img Image-mrr-w29 \
	sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb \
	initramfs-gravity-v11-vibrator-modfix.img leds-qpnp-vibrator-gpio.ko > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
gravity-v11-vibrator-modfix is an incremental repack of gravity-v10-vibrator.
Only the vibrator module was rebuilt with the running kernel vermagic
7.2.0-g9814fb2a88ea-dirty and moved before the audio loader's first failure.
Image, DTB, audio, microphone, SmartPA, q6routing and gravity are unchanged.
v9 and v10 remain available for rollback.
EOF
echo "built $OUT"
