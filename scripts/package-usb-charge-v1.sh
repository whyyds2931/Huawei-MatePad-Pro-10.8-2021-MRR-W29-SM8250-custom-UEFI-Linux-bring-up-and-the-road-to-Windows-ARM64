#!/usr/bin/env bash
# Assemble the isolated USB/charging follow-up on top of the current v2.
# This never flashes or reboots and leaves the v2 artifacts untouched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${USB_CHARGE_BASE:-$ROOT/out/bt-a2dp-experiment-v2}"
OUT="${USB_CHARGE_OUT:-$ROOT/out/usb-charge-v1}"
BUILD="${USB_CHARGE_BUILD:-/home/whyyds/matepad-linux-build-gravity-v1}"
DTB_NAME="${USB_CHARGE_DTB_NAME:-sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge.dtb}"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
WORK="${USB_CHARGE_WORK:-/home/whyyds/mrr-usb-charge-v1}"

die() { echo "error: $*" >&2; exit 1; }
command -v gzip >/dev/null || die "gzip is required"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"
for f in "$BASE/recovery-bt-a2dp-experiment.img" \
         "$BASE/recovery_vbmeta-bt-a2dp-experiment-unlocked.img" \
         "$BASE/initramfs-bt-a2dp.img" \
         "$BUILD/arch/arm64/boot/Image" \
         "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"; do
  [[ -s "$f" ]] || die "missing input: $f"
done

rm -rf "$WORK"
mkdir -p "$OUT" "$WORK"
gzip -n -c "$BUILD/arch/arm64/boot/Image" > "$WORK/Image.gz"
cp -f "$BASE/initramfs-bt-a2dp.img" "$WORK/initramfs.img"
cat > "$WORK/usb-charge-v1.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 stable-v2 USB Type-C charging follow-up";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/usb-charge-v1.its" "$WORK/usb-charge-v1.fit" >/dev/null

cp -f "$BASE/recovery-bt-a2dp-experiment.img" "$OUT/recovery-usb-charge-v1.img"
dd if="$WORK/usb-charge-v1.fit" of="$OUT/recovery-usb-charge-v1.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-bt-a2dp-experiment-unlocked.img" \
  "$OUT/recovery_vbmeta-usb-charge-v1-unlocked.img"
cp -f "$BUILD/arch/arm64/boot/Image" "$OUT/Image-mrr-w29"
cp -f "$BUILD/arch/arm64/boot/dts/qcom/$DTB_NAME" "$OUT/$DTB_NAME"
cp -f "$BASE/initramfs-bt-a2dp.img" "$OUT/initramfs-usb-charge-v1.img"
cp -f "$BUILD/.config" "$OUT/kernel.config"

(cd "$OUT" && sha256sum recovery-usb-charge-v1.img \
  recovery_vbmeta-usb-charge-v1-unlocked.img Image-mrr-w29 \
  "$DTB_NAME" initramfs-usb-charge-v1.img kernel.config > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
USB/charging follow-up v1; not flashed or rebooted.
Baseline: out/bt-a2dp-experiment-v2 (including its validated audio/radio/
sensor configuration and initramfs). v2 files remain unchanged for rollback.
Changes: CONFIG_CHARGER_QCOM_SMB5=y; PM8150B charger/FG/Type-C restored;
DWC3 role-switch, HS/SS endpoint graph and QMP USB3 PHY restored; the
diagnostic qcom,select-utmi-as-pipe-clk override is removed.
Audio, Bluetooth, Wi-Fi and sensor DTS/configuration are otherwise inherited.
Rollback: use the preserved v2 recovery and vbmeta pair.
EOF
echo "USB/charging package ready: $OUT"
ls -lh "$OUT"/recovery-usb-charge-v1.img "$OUT"/recovery_vbmeta-usb-charge-v1-unlocked.img \
  "$OUT"/Image-mrr-w29 "$OUT"/$DTB_NAME "$OUT"/initramfs-usb-charge-v1.img
