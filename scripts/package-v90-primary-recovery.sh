#!/usr/bin/env bash
# Build-only v90 recovery FIT package. Never flashes or reboots.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/v90-primary/recovery-v90"
WORK="$OUT/work"
KERNEL_SRC="$ROOT/out/v90-primary/Image-v90-primary"
DTB_SRC="$ROOT/out/v90-primary/sm8250-huawei-mrr-w29-gpu-audio-v90.dtb"
BASE_RECOVERY="$ROOT/out/dualboot-mrr-w29-v89-tdm-backend/recovery-mrr-w29.img"
V89_VBMETA="$ROOT/out/dualboot-mrr-w29-v89-tdm-backend/recovery_vbmeta-mrr-w29-unlocked.img"
RAMDISK_SRC="$ROOT/out/candidate-v87-acf/initramfs.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"

for f in "$KERNEL_SRC" "$DTB_SRC" "$BASE_RECOVERY" "$V89_VBMETA" "$RAMDISK_SRC" "$MKIMAGE"; do
  test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done

rm -rf "$WORK"
mkdir -p "$WORK/root/lib/modules/v90" "$WORK/root/bin"

gzip -dc "$RAMDISK_SRC" | (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -m 0755 "$ROOT/scripts/load-v90-audio.sh" "$WORK/root/bin/load-v90-audio"
test -x "$ROOT/out/v90-primary/pcm-prepare-v90.aarch64" || {
  echo "missing PREPARE probe: $ROOT/out/v90-primary/pcm-prepare-v90.aarch64" >&2
  exit 1
}
install -m 0755 "$ROOT/out/v90-primary/pcm-prepare-v90.aarch64" \
  "$WORK/root/bin/pcm-prepare-v90"
install -m 0755 "$ROOT/scripts/prepare-v90-primary.sh" \
  "$WORK/root/bin/prepare-v90-primary"

modules=(
  sound/soundcore.ko
  sound/core/snd.ko sound/core/snd-pcm.ko sound/core/snd-timer.ko
  sound/core/snd-compress.ko sound/core/snd-hwdep.ko
  sound/core/snd-pcm-dmaengine.ko sound/core/snd-rawmidi.ko
  drivers/media/mc/mc.ko drivers/slimbus/slimbus.ko
  drivers/soundwire/soundwire-bus.ko drivers/soundwire/soundwire-qcom.ko
  drivers/soc/qcom/qmi_helpers.ko drivers/soc/qcom/pdr_interface.ko
  drivers/soc/qcom/qcom_pdr_msg.ko drivers/soc/qcom/apr.ko
  sound/soc/snd-soc-core.ko sound/soc/soc-usb.ko
  drivers/i2c/busses/i2c-qcom-geni.ko
  sound/usb/snd-usbmidi-lib.ko sound/usb/snd-usb-audio.ko
  sound/soc/qcom/snd-soc-qcom-common.ko
  sound/soc/qcom/snd-soc-qcom-sdw.ko
  sound/soc/qcom/snd-soc-qcom-offload-utils.ko
  sound/soc/qcom/qdsp6/snd-q6dsp-common.ko
  sound/soc/qcom/qdsp6/q6core.ko sound/soc/qcom/qdsp6/q6afe.ko
  sound/soc/qcom/qdsp6/q6afe-dai.ko sound/soc/qcom/qdsp6/q6afe-clocks.ko
  sound/soc/qcom/qdsp6/q6adm.ko sound/soc/qcom/qdsp6/q6routing.ko
  sound/soc/qcom/qdsp6/q6asm.ko sound/soc/qcom/qdsp6/q6asm-dai.ko
  sound/soc/qcom/qdsp6/snd-q6apm.ko
  sound/soc/qcom/qdsp6/q6apm-dai.ko
  sound/soc/qcom/qdsp6/q6apm-lpass-dais.ko
  sound/soc/qcom/qdsp6/q6prm.ko sound/soc/qcom/qdsp6/q6prm-clocks.ko
  sound/soc/qcom/snd-soc-mrr-kona.ko
)
for rel in "${modules[@]}"; do
  test -s "$ROOT/out/kernel-v90-primary/$rel" || { echo "missing module: $rel" >&2; exit 1; }
  cp -f "$ROOT/out/kernel-v90-primary/$rel" "$WORK/root/lib/modules/v90/$(basename "$rel")"
done

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-v90.img")
gzip -9 -c "$KERNEL_SRC" > "$WORK/Image-v90-primary.gz"
sed -e "s|__KERNEL__|$WORK/Image-v90-primary.gz|g" \
    -e "s|__RAMDISK__|$WORK/initramfs-v90.img|g" \
    -e "s|__DTB__|$DTB_SRC|g" \
    "$ROOT/scripts/v90-primary.its.in" > "$WORK/linux-v90.its"
"$MKIMAGE" -f "$WORK/linux-v90.its" "$WORK/linux-v90.fit" >/dev/null

fit_size=$(stat -c %s "$WORK/linux-v90.fit")
fit_offset=$((0x02000000))
recovery_size=$((96*1024*1024))
test "$((fit_offset + fit_size))" -lt "$recovery_size" || { echo "FIT exceeds recovery" >&2; exit 1; }
test "$fit_size" -le "$((0x4000 * 4096))" || { echo "FIT exceeds U-Boot read window" >&2; exit 1; }

cp -f "$BASE_RECOVERY" "$OUT/recovery-v90-primary.img"
dd if="$WORK/linux-v90.fit" of="$OUT/recovery-v90-primary.img" \
   bs=1M seek=$((fit_offset / 1048576)) conv=notrunc status=none
cmp -n "$fit_size" <(dd if="$OUT/recovery-v90-primary.img" bs=1M \
   skip=$((fit_offset / 1048576)) count=$(((fit_size + 1048575) / 1048576)) 2>/dev/null) \
   "$WORK/linux-v90.fit"
cp -f "$V89_VBMETA" "$OUT/recovery_vbmeta-v90-primary-unlocked.img"

(cd "$OUT" && sha256sum recovery-v90-primary.img recovery_vbmeta-v90-primary-unlocked.img \
  > SHA256SUMS)
printf 'FIT offset: 0x%x (%d) size: %d bytes\n' "$fit_offset" "$fit_offset" "$fit_size" > "$OUT/MANIFEST.txt"
printf 'kernel: %s\n' "$(sha256sum "$KERNEL_SRC" | awk '{print $1}')" >> "$OUT/MANIFEST.txt"
printf 'dtb: %s\n' "$(sha256sum "$DTB_SRC" | awk '{print $1}')" >> "$OUT/MANIFEST.txt"
printf 'initramfs: %s\n' "$(sha256sum "$WORK/initramfs-v90.img" | awk '{print $1}')" >> "$OUT/MANIFEST.txt"
printf 'build-only; no flash or reboot performed\n' >> "$OUT/MANIFEST.txt"
echo "built $OUT/recovery-v90-primary.img"
