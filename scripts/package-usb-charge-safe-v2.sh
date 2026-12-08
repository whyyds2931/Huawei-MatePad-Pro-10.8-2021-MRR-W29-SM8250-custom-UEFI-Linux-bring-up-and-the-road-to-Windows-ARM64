#!/usr/bin/env bash
# Package the conservative charger-only follow-up. No flash or reboot.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${USB_SAFE_BASE:-$ROOT/out/bt-a2dp-experiment-v2}"
OUT="${USB_SAFE_OUT:-$ROOT/out/usb-charge-safe-v2}"
BUILD="${USB_SAFE_BUILD:-/home/whyyds/matepad-linux-build-gravity-v1}"
DTB_NAME="sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge-safe.dtb"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
WORK="${USB_SAFE_WORK:-/home/whyyds/mrr-usb-charge-safe-v2}"
die(){ echo "error: $*" >&2; exit 1; }
command -v gzip >/dev/null || die "gzip is required"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"
for f in "$BASE/recovery-bt-a2dp-experiment.img" "$BASE/recovery_vbmeta-bt-a2dp-experiment-unlocked.img" "$BASE/initramfs-bt-a2dp.img" "$BUILD/arch/arm64/boot/Image" "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"; do
  [[ -s "$f" ]] || die "missing input: $f"
done
rm -rf "$WORK"; mkdir -p "$OUT" "$WORK"
gzip -n -c "$BUILD/arch/arm64/boot/Image" > "$WORK/Image.gz"
cp -f "$BASE/initramfs-bt-a2dp.img" "$WORK/initramfs.img"
cat > "$WORK/usb-safe-v2.its" <<EOF
/dts-v1/;
/ {
 description = "MRR-W29 safe USB2 peripheral plus PM8150B charging";
 #address-cells = <1>;
 images {
  kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
  ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
  fdt { data = /incbin/("$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
 };
 configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/usb-safe-v2.its" "$WORK/usb-safe-v2.fit" >/dev/null
cp -f "$BASE/recovery-bt-a2dp-experiment.img" "$OUT/recovery-usb-charge-safe-v2.img"
dd if="$WORK/usb-safe-v2.fit" of="$OUT/recovery-usb-charge-safe-v2.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-bt-a2dp-experiment-unlocked.img" "$OUT/recovery_vbmeta-usb-charge-safe-v2-unlocked.img"
cp -f "$BUILD/arch/arm64/boot/Image" "$OUT/Image-mrr-w29"
cp -f "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME" "$OUT/$DTB_NAME"
cp -f "$BASE/initramfs-bt-a2dp.img" "$OUT/initramfs-usb-charge-safe-v2.img"
cp -f "$BUILD/.config" "$OUT/kernel.config"
(cd "$OUT" && sha256sum recovery-usb-charge-safe-v2.img recovery_vbmeta-usb-charge-safe-v2-unlocked.img Image-mrr-w29 "$DTB_NAME" initramfs-usb-charge-safe-v2.img kernel.config > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
Safe USB/charging follow-up v2; not flashed or rebooted.
Keeps v2 fixed USB2 peripheral/high-speed DWC3 and g_serial COM path.
Adds only CONFIG_CHARGER_QCOM_SMB5=y and PM8150B charger/fuel-gauge/vbus.
Type-C role-switch, OTG and QMP USB3 remain disabled pending a separate test.
Audio, Bluetooth, Wi-Fi and sensors inherit v2 unchanged.
EOF
echo "safe USB/charging package ready: $OUT"
ls -lh "$OUT"/recovery-usb-charge-safe-v2.img "$OUT"/recovery_vbmeta-usb-charge-safe-v2-unlocked.img "$OUT"/$DTB_NAME
