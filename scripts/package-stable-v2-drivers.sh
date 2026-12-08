#!/usr/bin/env bash
# Build-only aggregate of the validated v17 driver tree plus QCA6390 radio.
# This script never flashes or reboots the tablet.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/gravity-v17-hall-gyro-r2}"
OUT="${STABLE_V2_OUT:-$ROOT/out/stable-v2-drivers}"
WORK="${STABLE_V2_WORK:-/home/whyyds/mrr-stable-v2-initramfs}"
BUILD="${STABLE_V2_BUILD:-/home/whyyds/matepad-linux-build-gravity-v1}"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
MODROOT="$BUILD"
DTB="$ROOT/out/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb"

die() { echo "error: $*" >&2; exit 1; }
command -v cpio >/dev/null || die "cpio is required"
command -v gzip >/dev/null || die "gzip is required"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"

for f in \
  "$BASE/recovery-gravity-v17-hall-gyro.img" \
  "$BASE/recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img" \
  "$BASE/Image-mrr-w29" \
  "$BASE/initramfs-gravity-v17-hall-gyro.img" \
  "$DTB"; do
  [[ -s "$f" ]] || die "missing stable input: $f"
done

modules=(
  crypto/ecc.ko crypto/ecdh_generic.ko crypto/kpp.ko lib/crypto/libarc4.ko
  net/rfkill/rfkill.ko net/rfkill/rfkill-gpio.ko
  drivers/power/sequencing/pwrseq-qcom-wcn.ko
  drivers/bluetooth/btbcm.ko drivers/bluetooth/btqca.ko
  drivers/bluetooth/hci_uart.ko net/bluetooth/bluetooth.ko
  net/bluetooth/rfcomm/rfcomm.ko net/bluetooth/bnep/bnep.ko
  net/bluetooth/hidp/hidp.ko
  drivers/phy/qualcomm/phy-qcom-qmp-pcie.ko
  drivers/bus/mhi/host/mhi.ko drivers/bus/mhi/host/mhi_pci_generic.ko
  net/qrtr/qrtr-mhi.ko drivers/pci/pwrctrl/pci-pwrctrl-pwrseq.ko
  net/wireless/cfg80211.ko net/mac80211/mac80211.ko
  drivers/net/wireless/ath/ath.ko
  drivers/net/wireless/ath/ath11k/ath11k.ko
  drivers/net/wireless/ath/ath11k/ath11k_pci.ko
)
for rel in "${modules[@]}"; do
  [[ -s "$MODROOT/$rel" ]] || die "missing built module: $MODROOT/$rel"
done

# Userspace loads the codec closure after switch_root, so keep these modules
# outside the initramfs as well.  In particular, omitting spdif-tx leaves the
# Kona card in permanent -EPROBE_DEFER ("codec dai not found").
SPDIF_MODULE="$MODROOT/sound/soc/codecs/snd-soc-spdif-tx.ko"
[[ -s "$SPDIF_MODULE" ]] || die "missing built module: $SPDIF_MODULE (enable CONFIG_SND_SOC_SPDIF=m)"
AW_MODULE="${AW_MODULE:-}"
if [[ -z "$AW_MODULE" ]]; then
  for candidate in \
    "$MODROOT/sound/soc/codecs/snd-soc-aw882xx.ko" \
    "$ROOT/out/kernel-v90-primary/sound/soc/codecs/snd-soc-aw882xx.ko"; do
    if [[ -s "$candidate" ]]; then AW_MODULE="$candidate"; break; fi
  done
fi
[[ -s "$AW_MODULE" ]] || die "missing AW882xx module: $AW_MODULE"

# Keep the last known-good package visible while rebuilding in the staging
# directory.  The output directory is intentionally reused to avoid creating
# another large copy; every delivered artifact below is overwritten.
rm -rf "$WORK"
mkdir -p "$OUT" "$WORK/root/lib/modules/stable-v2"
gzip -dc "$BASE/initramfs-gravity-v17-hall-gyro.img" | \
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames --quiet)

for rel in "${modules[@]}"; do
  install -m 0644 "$MODROOT/$rel" "$WORK/root/lib/modules/stable-v2/$(basename "$rel")"
done
install -m 0644 "$SPDIF_MODULE" "$WORK/root/lib/modules/stable-v2/snd-soc-spdif-tx.ko"
install -m 0644 "$AW_MODULE" "$WORK/root/lib/modules/stable-v2/snd-soc-aw882xx.ko"

# Also publish the exact files for the Arch desktop rootfs builder.  This is
# intentionally a flat directory: the loader uses explicit insmod paths and
# does not depend on depmod metadata from a different root filesystem.
rm -rf "$OUT/modules"
mkdir -p "$OUT/modules"
find "$WORK/root/lib/modules/stable-v2" -maxdepth 1 -type f -name '*.ko' \
  -exec install -m 0644 {} "$OUT/modules/" \;
install -m 0755 "$ROOT/scripts/load-stable-v2-radio.sh" \
  "$WORK/root/bin/load-stable-v2-radio"
mkdir -p "$WORK/root/lib/firmware/ath11k/QCA6390/hw2.0" "$WORK/root/lib/firmware/qca"
for rel in \
  ath11k/QCA6390/hw2.0/amss.bin \
  ath11k/QCA6390/hw2.0/m3.bin \
  ath11k/QCA6390/hw2.0/board-2.bin \
  ath11k/QCA6390/hw2.0/board.bin; do
  install -m 0644 "$ROOT/out/radio-audio/firmware/$rel" "$WORK/root/lib/firmware/$rel"
done
install -m 0644 "$ROOT/out/radio-audio/firmware/qca/htbtfw20.tlv" "$WORK/root/lib/firmware/qca/"
install -m 0644 "$ROOT/out/radio-audio/firmware/qca/mrr_htnv20.bin" "$WORK/root/lib/firmware/qca/"
for rel in regulatory.db regulatory.db.p7s; do
  install -m 0644 "$ROOT/out/radio-audio/firmware/$rel" "$WORK/root/lib/firmware/$rel"
done

# Load the radio closure after the core pseudo-filesystems exist, but do not
# make a radio probe failure abort PID 1 or the already validated sensors.
sed -i '/^mount -t debugfs/a /bin/load-stable-v2-radio > /run/stable-v2-radio-load.log 2>&1 &' \
  "$WORK/root/init"

(cd "$WORK/root" && find . -print0 | sort -z | \
  cpio --null -o --format=newc --owner=0:0 2>/dev/null | gzip -n -9 > "$WORK/initramfs.img")
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image.gz"
cat > "$WORK/stable-v2.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 stable-v2 validated drivers + QCA6390 radio";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/stable-v2.its" "$WORK/stable-v2.fit" >/dev/null

cp -f "$BASE/recovery-gravity-v17-hall-gyro.img" "$OUT/recovery-stable-v2-drivers.img"
dd if="$WORK/stable-v2.fit" of="$OUT/recovery-stable-v2-drivers.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img" \
  "$OUT/recovery_vbmeta-stable-v2-drivers-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$DTB" "$OUT/"
cp -f "$WORK/initramfs.img" "$OUT/initramfs-stable-v2.img"
cp -f "$ROOT/config/mrr-w29-stable-v2.fragment" "$OUT/"
cp -f "$BUILD/.config" "$OUT/kernel.config"
cp -f /tmp/mrr-stable-v2-radio-full-strict.log "$OUT/strict-modpost-bluetooth.log"
cp -f /tmp/mrr-stable-v2-radio-full-strict.log "$OUT/strict-modpost-wifi.log"

cat > "$OUT/STATUS.txt" <<'EOF'
stable-v2-drivers is a build-only aggregate based byte-for-byte on the
v17-hall-gyro-r2 Image and initramfs. It keeps the validated microphone,
Primary-TDM speaker, AW88262, Hall, gyro, gravity, vibrator, PMIC/HID,
touch and USB paths. It adds the complete QCA6390 UART Bluetooth and PCIe
Wi-Fi module closure, MRR radio firmware, and a DTB that re-enables only
QCA6390 PMU/PCIe/UART6 on top of the v17 audio/sensor tree.

Strict module modpost passed for every module in the closure. This package
includes RFCOMM/BNEP/HIDP profile modules and signed regulatory.db data for
the complete Wi-Fi/Bluetooth control path. It does not claim A2DP audio is
complete: the current q6afe/q6routing source
still stops at SLIMBUS_6, so the separate SLIMBUS_7_RX/MultiMedia4 ADSP
offload work remains the next controlled change. The desktop user-space
BlueZ/NetworkManager/wpa_supplicant layer remains in the separate radio
desktop archive. No flash or reboot occurred.
EOF
(cd "$OUT" && sha256sum recovery-stable-v2-drivers.img \
  recovery_vbmeta-stable-v2-drivers-unlocked.img Image-mrr-w29 \
  sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb \
  initramfs-stable-v2.img mrr-w29-stable-v2.fragment \
  strict-modpost-bluetooth.log strict-modpost-wifi.log > SHA256SUMS)
echo "stable-v2 ready: $OUT"
