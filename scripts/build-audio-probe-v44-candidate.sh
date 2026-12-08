#!/usr/bin/env bash
# Build v44: remoteproc-only audio probe, based on the validated v38 desktop.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/candidate-v38-gpu-userdata-fallback"
OUT="$ROOT/out/candidate-v44-audio-probe"
WORK=/home/whyyds/mrr-audio-probe-v44-initramfs
FW="$ROOT/out/firmware/qcom/sm8250/huawei/mrr-w29"
KERNEL="$ROOT/out"

test -s "$BASE/initramfs.img"
test -s "$KERNEL/Image-mrr-w29"
test -s "$KERNEL/sm8250-huawei-mrr-w29-gpu-audio-probe.dtb"
test -s "$FW/adsp.mdt"
rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
mkdir -p "$WORK/lib/firmware/qcom/sm8250/huawei/mrr-w29"
cp -a "$FW/adsp.mdt" "$FW"/adsp.b* "$FW/slpi.mdt" "$FW"/slpi.b* \
      "$FW/cdsp.mdt" "$FW"/cdsp.b* "$WORK/lib/firmware/qcom/sm8250/huawei/mrr-w29/"
cp "$KERNEL/Image-mrr-w29" "$OUT/"
cp "$KERNEL/sm8250-huawei-mrr-w29-gpu-audio-probe.dtb" "$OUT/"
cp "$BASE/boot-uefi-v2.img" "$OUT/"
cp "$BASE/mrr_gt7382.ko" "$OUT/"
cp "$KERNEL/kernel.config" "$OUT/"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"
export OUT DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-probe.dtb INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip
bash "$ROOT/scripts/pack-esp.sh"
conf=$(mktemp -u)
mcopy -i "$OUT/mrr-w29-esp.img" ::/simpleinit.uefi.conf "$conf"
sed -i 's/consoleblank=0 panic=0/consoleblank=0 msm.separate_gpu_kms=1 panic=0/' "$conf"
mcopy -o -i "$OUT/mrr-w29-esp.img" "$conf" ::/simpleinit.uefi.conf
rm -f "$conf"
bash "$ROOT/scripts/verify-payload.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$ROOT/out/preflash-v2/boot.img" "$OUT/mrr-w29-patch-v2.img"
sha256sum "$OUT"/boot-uefi-v2.img "$OUT"/mrr-w29-patch-v2.img "$OUT"/Image-mrr-w29 "$OUT"/initramfs.img "$OUT"/sm8250-huawei-mrr-w29-gpu-audio-probe.dtb > "$OUT/SHA256SUMS"
echo "Candidate v44 remoteproc-only probe prepared: $OUT"
