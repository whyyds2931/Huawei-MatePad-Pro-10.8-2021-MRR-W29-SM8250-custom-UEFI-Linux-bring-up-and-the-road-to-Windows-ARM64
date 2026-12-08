#!/usr/bin/env bash
# v23 configuration and DTB; the only new functional kernel patch is MRR WC.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
src=/home/whyyds/matepad-linux-kernel
build=/home/whyyds/mrr-build-v24
base=$repo/out/candidate-v23-gpu
revision=${1:-v24}
case "$revision" in v24|v25) ;; *) exit 2 ;; esac
out=$repo/out/candidate-$revision-gpu-wc
patch=$repo/patches/0005-drm-simpledrm-mrr-wc-scanout.patch
mkdir -p "$out"
if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply --check "$patch"
    git -C "$src" apply "$patch"
fi
prep=$repo/patches/0006-drm-shmem-prepare-wc-pages-arm64.patch
if [ "$revision" = v25 ]; then
    if ! git -C "$src" apply --reverse --check "$prep" 2>/dev/null; then
        git -C "$src" apply --check "$prep"
        git -C "$src" apply "$prep"
    fi
elif git -C "$src" apply --reverse --check "$prep" 2>/dev/null; then
    echo 'Source already includes v25; refusing to label it v24' >&2
    exit 1
fi
cp "$base/kernel.config" "$build/.config"
make -C "$src" O="$build" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
cmp "$base/kernel.config" "$build/.config"
make -C "$src" O="$build" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 Image 2>&1 | tee "$out/build.log"
cp "$build/arch/arm64/boot/Image" "$out/Image-mrr-w29"
cp "$build/.config" "$out/kernel.config"
for f in boot-uefi-v2.img initramfs.img sm8250-huawei-mrr-w29-bringup.dtb mrr_gt7382.ko; do
    cp "$base/$f" "$out/$f"
done
OUT="$out" bash "$repo/scripts/pack-esp.sh"
cp "$base/simpleinit.uefi.conf" "$out/simpleinit.uefi.conf"
mcopy -o -i "$out/mrr-w29-esp.img" "$out/simpleinit.uefi.conf" ::/simpleinit.uefi.conf
OUT="$out" bash "$repo/scripts/verify-payload.sh"
python3 "$repo/scripts/pack_patch.py" "$out/mrr-w29-esp.img" "$repo/out/preflash-v2/boot.img" "$out/mrr-w29-patch-v2.img"
(cd "$out"; sha256sum boot-uefi-v2.img mrr-w29-patch-v2.img Image-mrr-w29 initramfs.img sm8250-huawei-mrr-w29-bringup.dtb > SHA256SUMS)
