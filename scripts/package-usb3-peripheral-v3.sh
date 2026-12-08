#!/usr/bin/env bash
# Package USB3 peripheral v3; never flashes or reboots.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${USB3_V3_BASE:-$ROOT/out/usb-charge-safe-v2}"
OUT="${USB3_V3_OUT:-$ROOT/out/usb3-peripheral-v3}"
BUILD="${USB3_V3_BUILD:-/home/whyyds/matepad-linux-build-gravity-v1}"
DTB_NAME="sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v3.dtb"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
WORK="${USB3_V3_WORK:-/home/whyyds/mrr-usb3-peripheral-v3}"
die(){ echo "error: $*" >&2; exit 1; }
command -v gzip >/dev/null || die "gzip is required"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"
for f in "$BASE/recovery-usb-charge-safe-v2.img" "$BASE/recovery_vbmeta-usb-charge-safe-v2-unlocked.img" "$BASE/initramfs-usb-charge-safe-v2.img" "$BUILD/arch/arm64/boot/Image" "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"; do
  [[ -s "$f" ]] || die "missing input: $f"
done
rm -rf "$WORK"; mkdir -p "$OUT" "$WORK"
gzip -n -c "$BUILD/arch/arm64/boot/Image" > "$WORK/Image.gz"
cp -f "$BASE/initramfs-usb-charge-safe-v2.img" "$WORK/initramfs.img"
cat > "$WORK/usb3-peripheral-v3.its" <<EOF
/dts-v1/;
/ {
 description = "MRR-W29 USB3 fixed peripheral v3";
 #address-cells = <1>;
 images {
  kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
  ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
  fdt { data = /incbin/("$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
 };
 configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/usb3-peripheral-v3.its" "$WORK/usb3-peripheral-v3.fit" >/dev/null
cp -f "$BASE/recovery-usb-charge-safe-v2.img" "$OUT/recovery-usb3-peripheral-v3.img"
dd if="$WORK/usb3-peripheral-v3.fit" of="$OUT/recovery-usb3-peripheral-v3.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-usb-charge-safe-v2-unlocked.img" "$OUT/recovery_vbmeta-usb3-peripheral-v3-unlocked.img"
cp -f "$BUILD/arch/arm64/boot/Image" "$OUT/Image-mrr-w29"
cp -f "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME" "$OUT/$DTB_NAME"
cp -f "$BASE/initramfs-usb-charge-safe-v2.img" "$OUT/initramfs-usb3-peripheral-v3.img"
cp -f "$BUILD/.config" "$OUT/kernel.config"
(cd "$OUT" && sha256sum recovery-usb3-peripheral-v3.img recovery_vbmeta-usb3-peripheral-v3-unlocked.img Image-mrr-w29 "$DTB_NAME" initramfs-usb3-peripheral-v3.img kernel.config > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
USB3 fixed-peripheral v3; not flashed or rebooted.
Baseline: usb-charge-safe-v2, including working COM27 USB2 gadget and PM8150B charging.
Only experiment: QMP USB3 PHY, SS endpoint graph and PIPE clock path.
Still disabled: OTG, usb-role-switch and PM8150B Type-C data-role switching.
Rollback: usb-charge-safe-v2 package.
EOF
echo "USB3 peripheral v3 ready: $OUT"
ls -lh "$OUT"/recovery-usb3-peripheral-v3.img "$OUT"/recovery_vbmeta-usb3-peripheral-v3-unlocked.img "$OUT"/$DTB_NAME
