#!/usr/bin/env bash
# Build-only v97: v91 Primary speaker path plus the W29 byte-offset mapping fix.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/out/v97-routing-fallback"
WORK="$OUT/work"
KERNEL="$ROOT/out/kernel-v90-primary/arch/arm64/boot/Image"
# The machine driver must be a thin module.  qcom-common and qcom-sdw are
# loaded separately below; embedding their objects here exports the same
# symbols twice and makes insmod reject the machine driver.
MODULE="$ROOT/out/kernel-v90-primary/mrr-v92-thin-module/snd-soc-mrr-kona.ko"
RPROC="$ROOT/out/kernel-v90-primary/rproc-v92"
RPMSG="$ROOT/out/kernel-v90-primary/rpmsg-v92"
QRTR="$ROOT/out/kernel-v90-primary/qrtr-v92"
RAMDISK="$ROOT/out/candidate-v87-acf/initramfs.img"
# Use the current non-PD GPU/audio DTB from the same incremental kernel tree.
# The older v91 capture DTB still carried four qcom,protection-domain entries;
# this firmware exposes no ServReg/PDR locator, so those entries defer all APR
# Q6 services and prevent the machine card from registering.
DTB="$ROOT/out/kernel-v90-primary/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-gpu-audio.dtb"
BASE="$ROOT/out/v90-primary/retry-primary-from-v89/recovery-v91-primary-from-v89.img"
VBMETA="$ROOT/out/v90-primary/retry-primary-from-v89/recovery_vbmeta-v91-primary-from-v89-unlocked.img"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"

for f in "$KERNEL" "$MODULE" "$RPROC/qcom_common.ko" \
         "$RPROC/qcom_q6v5.ko" "$RPROC/qcom_q6v5_pas.ko" \
         "$RPROC/qcom_sysmon.ko" "$RPROC/qcom_pil_info.ko" \
         "$RPMSG/qcom_glink_smem.ko" "$QRTR/qrtr.ko" "$QRTR/qrtr-smd.ko" \
         "$RAMDISK" "$DTB" "$BASE" "$VBMETA" "$MKIMAGE"; do
	test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done

mkdir -p "$OUT"
rm -rf "$WORK"
mkdir -p "$WORK/root/lib/modules/v90" "$WORK/root/bin"

# Keep the v90 loading contract: q6afe and q6afe-dai are modules in this
# kernel, so the repaired objects must be in the same initramfs as the
# matching ALSA/QDSP6/SoundWire closure.  Reusing the ACF-only ramdisk would
# silently leave the device on an older q6afe.ko.
gzip -dc "$RAMDISK" | (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -m 0755 "$ROOT/scripts/load-v90-audio.sh" "$WORK/root/bin/load-v90-audio"
if test -x "$ROOT/out/v90-primary/pcm-prepare-v90.aarch64"; then
	install -m 0755 "$ROOT/out/v90-primary/pcm-prepare-v90.aarch64" \
		"$WORK/root/bin/pcm-prepare-v90"
fi
install -m 0755 "$ROOT/scripts/prepare-v90-primary.sh" \
	"$WORK/root/bin/prepare-v90-primary"

modules=(
	sound/soundcore.ko
	sound/core/snd.ko sound/core/snd-pcm.ko sound/core/snd-timer.ko
	sound/core/snd-compress.ko sound/core/snd-hwdep.ko
	sound/core/snd-pcm-dmaengine.ko sound/core/snd-rawmidi.ko
	drivers/media/mc/mc.ko drivers/slimbus/slimbus.ko
	drivers/base/regmap/regmap-sdw.ko
	drivers/soundwire/soundwire-bus.ko drivers/soundwire/soundwire-qcom.ko
	drivers/soc/qcom/qmi_helpers.ko drivers/soc/qcom/pdr_interface.ko
	drivers/soc/qcom/qcom_pdr_msg.ko drivers/soc/qcom/apr.ko
	sound/soc/snd-soc-core.ko sound/soc/soc-usb.ko
	drivers/i2c/busses/i2c-qcom-geni.ko
	sound/usb/snd-usbmidi-lib.ko sound/usb/snd-usb-audio.ko
	sound/soc/qcom/snd-soc-qcom-common.ko
	sound/soc/qcom/snd-soc-qcom-sdw.ko
	sound/soc/qcom/snd-soc-qcom-offload-utils.ko
	drivers/pinctrl/qcom/pinctrl-lpass-lpi.ko
	drivers/pinctrl/qcom/pinctrl-sm8250-lpass-lpi.ko
	sound/soc/codecs/snd-soc-wcd-classh.ko
	sound/soc/codecs/snd-soc-wcd-common.ko
	sound/soc/codecs/snd-soc-wcd-mbhc.ko
	sound/soc/codecs/snd-soc-wcd938x.ko
	sound/soc/codecs/snd-soc-wcd938x-sdw.ko
	sound/soc/codecs/snd-soc-lpass-macro-common.ko
	sound/soc/codecs/snd-soc-lpass-rx-macro.ko
	sound/soc/codecs/snd-soc-lpass-tx-macro.ko
	sound/soc/codecs/snd-soc-lpass-va-macro.ko
	sound/soc/codecs/snd-soc-aw882xx.ko
	sound/soc/qcom/qdsp6/snd-q6dsp-common.ko
	sound/soc/qcom/qdsp6/q6core.ko sound/soc/qcom/qdsp6/q6afe.ko
	sound/soc/qcom/qdsp6/q6afe-dai.ko sound/soc/qcom/qdsp6/q6afe-clocks.ko
	sound/soc/qcom/qdsp6/q6adm.ko sound/soc/qcom/qdsp6/q6routing.ko
	sound/soc/qcom/qdsp6/q6asm.ko sound/soc/qcom/qdsp6/q6asm-dai.ko
	sound/soc/qcom/qdsp6/snd-q6apm.ko
	sound/soc/qcom/qdsp6/q6apm-dai.ko
	sound/soc/qcom/qdsp6/q6apm-lpass-dais.ko
	sound/soc/qcom/qdsp6/q6prm.ko sound/soc/qcom/qdsp6/q6prm-clocks.ko
)
for rel in "${modules[@]}"; do
	test -s "$ROOT/out/kernel-v90-primary/$rel" || {
		echo "missing module: $rel" >&2
		exit 1
	}
	cp -f "$ROOT/out/kernel-v90-primary/$rel" \
		"$WORK/root/lib/modules/v90/$(basename "$rel")"
done
# The ADSP node is present in the DTB but its remoteproc/rpmsg drivers are
# loaded from this matching build before q6core/q6afe. Without them APR
# services never appear and the machine card stays deferred.
for rel in qrtr.ko qrtr-smd.ko qcom_glink_smem.ko qcom_common.ko qcom_sysmon.ko qcom_pil_info.ko qcom_q6v5.ko qcom_q6v5_pas.ko; do
	case "$rel" in
		qrtr.ko|qrtr-smd.ko) src="$QRTR/$rel" ;;
		qcom_glink_smem.ko) src="$RPMSG/$rel" ;;
		*) src="$RPROC/$rel" ;;
	esac
	cp -f "$src" "$WORK/root/lib/modules/v90/$rel"
done
cp -f "$MODULE" "$WORK/root/lib/modules/v90/snd-soc-mrr-kona.ko"

(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-v97.img")
gzip -9 -c "$KERNEL" > "$WORK/Image-v97.gz"
cat > "$WORK/linux-v97.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 v97 playback routing fallback";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-v97.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-v97.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-v97.its" "$WORK/linux-v97.fit" >/dev/null

cp -f "$BASE" "$OUT/recovery-v97-routing-fallback.img"
dd if="$WORK/linux-v97.fit" of="$OUT/recovery-v97-routing-fallback.img" \
	bs=1M seek=32 conv=notrunc status=none
cp -f "$VBMETA" "$OUT/recovery_vbmeta-v97-routing-fallback-unlocked.img"
cp -f "$KERNEL" "$OUT/Image-mrr-w29"
cp -f "$MODULE" "$OUT/snd-soc-mrr-kona.ko"
cp -f "$DTB" "$OUT/sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb"

(cd "$OUT" && sha256sum recovery-v97-routing-fallback.img \
	recovery_vbmeta-v97-routing-fallback-unlocked.img Image-mrr-w29 \
	snd-soc-mrr-kona.ko sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
v94 ASM and ADM S32 bit-width candidate; build only, no flash or reboot.

Changed source: linux/sound/soc/qcom/qdsp6/q6routing.c and q6asm-dai.c
  TDM slot mapping: {0,1,2,3} -> {0,4,8,12} byte offsets for 32-bit slots.
Diagnostics: q6afe TDM payload, group config/enable, slot mapping and
DEVICE_START return values are emitted by the rebuilt kernel.
Microphone path remains TX_CODEC_DMA_TX_3 and uses the unchanged v91 DTB.
The initramfs carries the matching v90 module closure; q6afe.ko and
q6afe-dai.ko are rebuilt from the v97 source tree.
The machine module is the strict-modpost thin build from
out/kernel-v90-primary/mrr-v92-thin-module and depends on the separately
loaded snd-soc-qcom-common/snd-soc-qcom-sdw modules.
The initramfs also carries qrtr/qrtr-smd, qcom_glink_smem, qcom_common,
qcom_sysmon, qcom_pil_info and qcom_q6v5 PAS modules. load-v90-audio starts
remoteproc0 before loading the Q6 audio modules so APR/Q6 DAI registration is
available in the minimal initramfs.
EOF
echo "built $OUT/recovery-v97-routing-fallback.img"



