#!/usr/bin/env bash
# Build v43 from the validated v38 GPU/userdata baseline and enable only the
# WCD938x/SoundWire microphone path. The real userdata remains RO+OverlayFS.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/candidate-v38-gpu-userdata-fallback"
KERNEL="$ROOT/out"
OUT="$ROOT/out/candidate-v43-audio-mic"
WORK=/home/whyyds/mrr-audio-mic-v43-initramfs
FW="$ROOT/out/firmware/qcom/sm8250/huawei/mrr-w29"

test -s "$BASE/initramfs.img"
test -s "$KERNEL/Image-mrr-w29"
test -s "$KERNEL/sm8250-huawei-mrr-w29-gpu-audio-mic.dtb"
test -s "$FW/adsp.mdt"
test ! -e "$WORK"
rm -rf "$OUT"
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)

# Firmware was extracted from this MRR-W29 dump and is staged under the exact
# path requested by the ADSP node.
mkdir -p "$WORK/lib/firmware/qcom/sm8250/huawei/mrr-w29"
cp -a "$FW/adsp.mdt" "$FW"/adsp.b* "$FW/slpi.mdt" "$FW"/slpi.b* "$FW/cdsp.mdt" "$FW"/cdsp.b* "$WORK/lib/firmware/qcom/sm8250/huawei/mrr-w29/"

cp "$KERNEL/Image-mrr-w29" "$OUT/"
cp "$KERNEL/sm8250-huawei-mrr-w29-gpu-audio-mic.dtb" "$OUT/"
cp "$BASE/boot-uefi-v2.img" "$OUT/"
cp "$BASE/mrr_gt7382.ko" "$OUT/"
cp "$KERNEL/kernel.config" "$OUT/"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"

export OUT
export DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-mic.dtb
export INITRD="$OUT/initramfs.img"
export KERNEL_COMPRESSION=gzip
bash "$ROOT/scripts/pack-esp.sh"
# Preserve the v38 separate GPU KMS routing while testing audio.
conf=$(mktemp -u)
mcopy -i "$OUT/mrr-w29-esp.img" ::/simpleinit.uefi.conf "$conf"
sed -i 's/consoleblank=0 panic=0/consoleblank=0 msm.separate_gpu_kms=1 panic=0/' "$conf"
mcopy -o -i "$OUT/mrr-w29-esp.img" "$conf" ::/simpleinit.uefi.conf
rm -f "$conf"
bash "$ROOT/scripts/verify-payload.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$ROOT/out/preflash-v2/boot.img" "$OUT/mrr-w29-patch-v2.img"
sha256sum "$OUT"/boot-uefi-v2.img "$OUT"/mrr-w29-patch-v2.img "$OUT"/Image-mrr-w29 "$OUT"/initramfs.img "$OUT"/sm8250-huawei-mrr-w29-gpu-audio-mic.dtb > "$OUT/SHA256SUMS"
echo "Candidate v43 audio microphone prepared: $OUT"
