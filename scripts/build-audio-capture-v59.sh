#!/usr/bin/env bash
# Build-only v59 MRR WCD capture candidate. Never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb
FEATURE_FRAGMENT="$ROOT/config/mrr-w29-audio-capture-v59.fragment"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
LOG="${BUILD_LOG:-$ROOT/logs/build-audio-capture-v59.log}"
[[ -d "$KERNEL_SRC" && -f "$FEATURE_FRAGMENT" ]] || exit 1

# Remove all legacy timeout/vote patches first, then apply only the scoped
# LPASS handoff compatibility patch. AFE parameter/port failures stay fatal.
# The kernel checkout is shared by the older audio candidates.  If one of
# those candidates left its broad "continue on timeout" hunks in q6afe.c,
# reverse-applying them can fail because 0012 changes nearby context.  The
# q6afe file has no board-specific edits outside these candidate patches, so
# restore that one file to the repository revision before applying v59.
AFE_SRC="$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c"
if grep -Eq 'qcom,mrr-audio-compat|LPASS hardware vote .*continuing' "$AFE_SRC"; then
  git -C "$KERNEL_SRC" checkout -- sound/soc/qcom/qdsp6/q6afe.c
fi
SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"
if git -C "$KERNEL_SRC" apply --reverse --check "$ROOT/patches/0012-q6afe-mrr-preconfigured-lpass.patch" 2>/dev/null; then
  git -C "$KERNEL_SRC" apply --reverse "$ROOT/patches/0012-q6afe-mrr-preconfigured-lpass.patch"
fi
if git -C "$KERNEL_SRC" apply --check "$ROOT/patches/0012-q6afe-mrr-preconfigured-lpass.patch"; then
  git -C "$KERNEL_SRC" apply "$ROOT/patches/0012-q6afe-mrr-preconfigured-lpass.patch"
else
  echo "error: v59 LPASS compatibility patch does not apply cleanly" >&2
  exit 1
fi
bash "$ROOT/scripts/apply-dts.sh"
python3 "$ROOT/scripts/apply-mrr-kona-driver.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6afe-tdm-group.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6afe-tdm-ctrl.py" "$KERNEL_SRC"
python3 "$ROOT/patches/q6routing-s32.py" "$KERNEL_SRC"
python3 "$ROOT/patches/sm8250-pri-tdm.py" "$KERNEL_SRC"
python3 "$ROOT/scripts/validate-audio-v59.py" "$KERNEL_SRC"
mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$ROOT/out"
cd "$KERNEL_SRC"
if [[ ! -f "$KBUILD_OUTPUT/.config" ]]; then
  make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
fi
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KBUILD_OUTPUT" \
  "$KBUILD_OUTPUT/.config" "$ROOT/config/mrr-w29.fragment" "$FEATURE_FRAGMENT"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
cfg="$KBUILD_OUTPUT/.config"
grep -q '^CONFIG_SND_SOC_MRR_KONA=m$' "$cfg"
grep -q '^CONFIG_SND_SOC_QDSP6_AFE=y$' "$cfg"
grep -q '^CONFIG_SOUNDWIRE=y$' "$cfg"
grep -q '^CONFIG_INTERCONNECT_QCOM_SM8250=y$' "$cfg"
grep -q '^# CONFIG_SND_SOC_SM8250 is not set$' "$cfg"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS" Image "qcom/$DTB_NAME" 2>&1 | tee "$LOG"
if [[ ! -s "$KBUILD_OUTPUT/Module.symvers" && -s "$KBUILD_OUTPUT/vmlinux.symvers" ]]; then cp -f "$KBUILD_OUTPUT/vmlinux.symvers" "$KBUILD_OUTPUT/Module.symvers"; fi
MODULE_SRC="$KBUILD_OUTPUT/mrr-v59-module"
rm -rf "$MODULE_SRC"; mkdir -p "$MODULE_SRC"
cp -f "$KERNEL_SRC/sound/soc/qcom/"{mrr-kona.c,common.c,common.h,sdw.c,sdw.h,usb_offload_utils.h,lpass-cpu.c,lpass-platform.c,lpass-cdc-dma.c} "$MODULE_SRC/"
cat > "$MODULE_SRC/Makefile" <<EOF
obj-m := snd-soc-mrr-kona.o
snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o lpass-cpu.o lpass-platform.o lpass-cdc-dma.o
ccflags-y += -I$KERNEL_SRC/sound/soc/qcom
EOF
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" modules_prepare >/dev/null
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" M="$MODULE_SRC" modules 2>&1 | tee -a "$LOG"
IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
DTB="$KBUILD_OUTPUT/arch/arm64/boot/dts/qcom/$DTB_NAME"
MODULE="$MODULE_SRC/snd-soc-mrr-kona.ko"
[[ -s "$IMAGE" && -s "$DTB" && -s "$MODULE" ]]
OUT="$ROOT/out/candidate-v59-audio-capture"; rm -rf "$OUT"; mkdir -p "$OUT"
cp -f "$IMAGE" "$OUT/Image-mrr-w29"; cp -f "$DTB" "$OUT/$DTB_NAME"; cp -f "$MODULE" "$OUT/"; cp -f "$cfg" "$OUT/kernel.config"
sha256sum "$OUT"/Image-mrr-w29 "$OUT"/$DTB_NAME "$OUT"/snd-soc-mrr-kona.ko > "$OUT/SHA256SUMS"
python3 "$ROOT/scripts/validate-audio-v59.py" "$KERNEL_SRC" "$OUT/$DTB_NAME"
echo "v59 build-only candidate ready: $OUT"
