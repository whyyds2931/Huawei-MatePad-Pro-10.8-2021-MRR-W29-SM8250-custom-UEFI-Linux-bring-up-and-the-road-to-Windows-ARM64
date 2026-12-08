set -e
ROOT=/mnt/h/matepad-linux
BASE=$ROOT/out/candidate-v58-audio-capture-flash
OUT=$ROOT/out/candidate-v59-gpu-card1
WORK=/home/whyyds/mrr-v59-gpu-card1
rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"
(cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
cp "$ROOT/scripts/start-desktop-ram.sh" "$WORK/bin/mrr-start-desktop"
chmod 755 "$WORK/bin/mrr-start-desktop"
sed -i 's@/dev/dri/card0@/dev/dri/card1@g; s@renderer=${MRR_DESKTOP_RENDERER:-fbdev}@renderer=${MRR_DESKTOP_RENDERER:-gpu-full}@' "$WORK/bin/mrr-start-desktop"
cp "$ROOT/scripts/start-persistent-desktop.sh" "$WORK/bin/mrr-start-persistent"
chmod 755 "$WORK/bin/mrr-start-persistent"
sed -i 's@MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image /bin/mrr-start-desktop@MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image MRR_DESKTOP_RENDERER=gpu-full MRR_GPU_SHIM=/lib/mrr-simpledrm-atomic.so MRR_GPU_DRI=/lib/mrr-gpu-userspace/usr/lib/dri /bin/mrr-start-desktop@' "$WORK/bin/mrr-start-persistent"
for n in Image-mrr-w29 boot-uefi-v2.img kernel.config mrr_gt7382.ko; do cp "$BASE/$n" "$OUT/"; done
cp "$BASE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" "$OUT/"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"
OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip bash "$ROOT/scripts/pack-esp.sh"
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$ROOT/out/boot-stock.img" "$OUT/mrr-w29-patch-v59.img"
OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb INITRD="$OUT/initramfs.img" bash "$ROOT/scripts/verify-payload.sh"
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v59.img Image-mrr-w29 initramfs.img sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb > SHA256SUMS)
echo BUILT
cat "$OUT/SHA256SUMS"
