#!/usr/bin/env bash
# Build-only v57 WCD938x capture candidate. This script never calls fastboot.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb
FEATURE_FRAGMENT="$ROOT/config/mrr-w29-audio-capture-v57.fragment"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
LOG="${BUILD_LOG:-$ROOT/logs/build-audio-capture-v57.log}"

[[ -d "$KERNEL_SRC" ]] || { echo "missing KERNEL_SRC: $KERNEL_SRC" >&2; exit 1; }
[[ -f "$FEATURE_FRAGMENT" ]] || { echo "missing feature fragment" >&2; exit 1; }

# Keep the v38 desktop changes, but do not apply patches that turn AFE
# timeouts into success. A real DSP rejection must remain visible.
SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"
bash "$ROOT/scripts/apply-dts.sh"
python3 "$ROOT/scripts/apply-mrr-kona-driver.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6afe-tdm-group.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6afe-tdm-ctrl.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6routing-s32.py" "$KERNEL_SRC"
python3 "$ROOT/patches/sm8250-pri-tdm.py" "$KERNEL_SRC"
python3 "$ROOT/scripts/validate-audio-v57.py" "$KERNEL_SRC"

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$ROOT/out"
cd "$KERNEL_SRC"
if [[ ! -f "$KBUILD_OUTPUT/.config" ]]; then
  make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
fi
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KBUILD_OUTPUT" \
  "$KBUILD_OUTPUT/.config" "$ROOT/config/mrr-w29.fragment" "$FEATURE_FRAGMENT"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

cfg="$KBUILD_OUTPUT/.config"
grep -q '^CONFIG_SND_SOC_MRR_KONA=m$' "$cfg" || { echo 'MRR machine driver is not a module' >&2; exit 1; }
grep -q '^CONFIG_SND_SOC_QDSP6_AFE=y$' "$cfg" || { echo 'Q6AFE is not built in' >&2; exit 1; }
grep -q '^CONFIG_SOUNDWIRE=y$' "$cfg" || { echo 'SoundWire is not built in' >&2; exit 1; }
grep -q '^# CONFIG_SND_SOC_SM8250 is not set$' "$cfg" || { echo 'generic SM8250 machine driver is enabled' >&2; exit 1; }

DTB_TARGET="qcom/$DTB_NAME"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image "$DTB_TARGET" 2>&1 | tee "$LOG"
# The Image target emits vmlinux.symvers but does not create Module.symvers
# when no in-tree modules are built.  Feed the exported vmlinux symbols to
# the out-of-tree machine-driver modpost step so normal kernel exports are
# resolved and real driver omissions remain errors.
if [[ ! -s "$KBUILD_OUTPUT/Module.symvers" && -s "$KBUILD_OUTPUT/vmlinux.symvers" ]]; then
  cp -f "$KBUILD_OUTPUT/vmlinux.symvers" "$KBUILD_OUTPUT/Module.symvers"
fi

# Build only the MRR module as an external composite object.  The upstream
# qcom directory contains several unrelated modules whose optional symbols
# are not enabled for this tablet; asking Kbuild for all of them causes
# unrelated modpost failures.  common.c and sdw.c are folded into the MRR
# object, so the module has no dependency on separate helper .ko files.
MODULE_SRC="$KBUILD_OUTPUT/mrr-v57-module"
rm -rf "$MODULE_SRC"
mkdir -p "$MODULE_SRC"
cp -f "$KERNEL_SRC/sound/soc/qcom/mrr-kona.c" \
      "$KERNEL_SRC/sound/soc/qcom/common.c" \
      "$KERNEL_SRC/sound/soc/qcom/common.h" \
      "$KERNEL_SRC/sound/soc/qcom/sdw.c" \
      "$KERNEL_SRC/sound/soc/qcom/sdw.h" \
      "$KERNEL_SRC/sound/soc/qcom/usb_offload_utils.h" \
      "$KERNEL_SRC/sound/soc/qcom/lpass-cpu.c" \
      "$KERNEL_SRC/sound/soc/qcom/lpass-platform.c" \
      "$KERNEL_SRC/sound/soc/qcom/lpass-cdc-dma.c" "$MODULE_SRC/"
cat > "$MODULE_SRC/Makefile" <<EOF
obj-m := snd-soc-mrr-kona.o
snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o lpass-cpu.o lpass-platform.o lpass-cdc-dma.o
ccflags-y += -I$KERNEL_SRC/sound/soc/qcom
EOF
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  modules_prepare 2>&1 | tee -a "$LOG"
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" \
  CROSS_COMPILE="$CROSS_COMPILE" M="$MODULE_SRC" modules 2>&1 | tee -a "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
DTB="$KBUILD_OUTPUT/arch/arm64/boot/dts/qcom/$DTB_NAME"
MODULE="$MODULE_SRC/snd-soc-mrr-kona.ko"
[[ -s "$IMAGE" && -s "$DTB" && -s "$MODULE" ]] || {
  echo 'v57 build did not produce Image, DTB and machine module' >&2; exit 1;
}
OUT="$ROOT/out/candidate-v57-audio-capture"
mkdir -p "$OUT"
cp -f "$IMAGE" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/$DTB_NAME"
cp -f "$MODULE" "$OUT/"
cp -f "$cfg" "$OUT/kernel.config"
sha256sum "$OUT/Image-mrr-w29" "$OUT/$DTB_NAME" "$OUT/snd-soc-mrr-kona.ko" > "$OUT/SHA256SUMS"
echo "v57 build-only candidate ready: $OUT"
