#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
src=/home/whyyds/matepad-linux-kernel
build=/home/whyyds/mrr-build-v24
out=$repo/out/candidate-v27-radios
mkdir -p "$out"
# The v26 damage experiment failed visible testing. Keep its patch on disk
# for analysis but exclude it from this radio/audio test build.
damage=$repo/patches/0007-drm-sysfb-mrr-preserve-previous-damage.patch
if git -C "$src" apply --reverse --check "$damage" 2>/dev/null; then
    git -C "$src" apply --reverse "$damage"
fi
for p in 0005-drm-simpledrm-mrr-wc-scanout.patch 0006-drm-shmem-prepare-wc-pages-arm64.patch; do
    git -C "$src" apply --reverse --check "$repo/patches/$p"
done
cp "$repo/out/candidate-v25-gpu-wc/kernel.config" "$build/.config"
"$src/scripts/kconfig/merge_config.sh" -m -O "$build" "$build/.config" "$repo/config/mrr-w29-radios.fragment"
make -C "$src" O="$build" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
for symbol in ATH11K_PCI BT_HCIUART_QCA PHY_QCOM_QMP_PCIE POWER_SEQUENCING_QCOM_WCN PCI_PWRCTRL_PWRSEQ QCOM_Q6V5_PAS QCOM_APR QCOM_PD_MAPPER SND_SOC_QDSP6; do
    grep -qx "CONFIG_${symbol}=y" "$build/.config"
done
cp "$repo/dts/sm8250-huawei-mrr-w29-radios.dts" "$src/arch/arm64/boot/dts/qcom/"
make -C "$src" O="$build" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 Image qcom/sm8250-huawei-mrr-w29-radios.dtb 2>&1 | tee "$out/build.log"
cp "$build/arch/arm64/boot/Image" "$out/Image-mrr-w29"
cp "$build/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-radios.dtb" "$out/sm8250-huawei-mrr-w29-bringup.dtb"
cp "$build/.config" "$out/kernel.config"
git -C "$src" diff > "$out/kernel-source.diff"
echo 'Kernel and DTB ready; packaging and hardware checks still required.'
