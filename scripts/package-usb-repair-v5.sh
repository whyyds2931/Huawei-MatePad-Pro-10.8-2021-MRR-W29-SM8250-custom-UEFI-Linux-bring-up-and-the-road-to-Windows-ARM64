#!/usr/bin/env bash
# Package USB repair v5; never flashes or reboots.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${USB_V5_BASE:-$ROOT/out/usb3-peripheral-v4}"
OUT="${USB_V5_OUT:-$ROOT/out/usb-repair-v5}"
BUILD="${USB_V5_BUILD:-/home/whyyds/matepad-linux-build-gravity-v1}"
DTB_NAME="sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v5.dtb"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
WORK="${USB_V5_WORK:-/home/whyyds/mrr-usb-repair-v5}"
die(){ echo "error: $*" >&2; exit 1; }
command -v gzip >/dev/null || die "gzip is required"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"
for f in "$BASE/recovery-usb3-peripheral-v4.img" "$BASE/recovery_vbmeta-usb3-peripheral-v4-unlocked.img" "$BASE/initramfs-usb3-peripheral-v4.img" "$BUILD/arch/arm64/boot/Image" "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"; do [[ -s "$f" ]] || die "missing input: $f"; done
rm -rf "$WORK"; mkdir -p "$OUT" "$WORK"
gzip -n -c "$BUILD/arch/arm64/boot/Image" > "$WORK/Image.gz"
cp -f "$BASE/initramfs-usb3-peripheral-v4.img" "$WORK/initramfs.img"
cat > "$WORK/usb-repair-v5.its" <<EOF
/dts-v1/;
/ {
 description = "MRR-W29 USB repair v5 fixed USB2 peripheral";
 #address-cells = <1>;
 images {
  kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
  ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
  fdt { data = /incbin/("$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
 };
 configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/usb-repair-v5.its" "$WORK/usb-repair-v5.fit" >/dev/null
cp -f "$BASE/recovery-usb3-peripheral-v4.img" "$OUT/recovery-usb-repair-v5.img"
dd if="$WORK/usb-repair-v5.fit" of="$OUT/recovery-usb-repair-v5.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-usb3-peripheral-v4-unlocked.img" "$OUT/recovery_vbmeta-usb-repair-v5-unlocked.img"
cp -f "$BUILD/arch/arm64/boot/Image" "$OUT/Image-mrr-w29"
cp -f "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME" "$OUT/$DTB_NAME"
cp -f "$BASE/initramfs-usb3-peripheral-v4.img" "$OUT/initramfs-usb-repair-v5.img"
cp -f "$BUILD/.config" "$OUT/kernel.config"
(cd "$OUT" && sha256sum recovery-usb-repair-v5.img recovery_vbmeta-usb-repair-v5-unlocked.img Image-mrr-w29 "$DTB_NAME" initramfs-usb-repair-v5.img kernel.config > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
USB repair v5; not flashed or rebooted.
Keeps v4 audio/radio/gravity/charger stack but forces the known-good USB2 fixed-peripheral path.
QMP USB3, SS endpoint graph, Type-C role switch and PM8150B data-role switching are disabled.
This is a repair experiment, not a rollback package; v4 remains available for comparison.
EOF
echo "USB repair v5 ready: $OUT"
ls -lh "$OUT"/recovery-usb-repair-v5.img "$OUT"/recovery_vbmeta-usb-repair-v5-unlocked.img "$OUT"/$DTB_NAME
