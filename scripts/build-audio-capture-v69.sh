#!/usr/bin/env bash
# Build-only v69 q6afe diagnostic candidate. This script never calls fastboot.
#
# Single variable versus v57: the q6afe source.  Everything else (config
# fragments, python patches, machine module, DTB content) is identical to the
# v57 recipe.  The deprecated "swallow the DSP rejection" patches
# (0008-0012) live in patches/deprecated/ and must not be present in the
# kernel tree.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb
FEATURE_FRAGMENT="$ROOT/config/mrr-w29-audio-capture-v57.fragment"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
LOG="${BUILD_LOG:-$ROOT/logs/build-audio-capture-v69.log}"
OUTDIR="$ROOT/out/candidate-v69-q6afe-ready"

[[ -d "$KERNEL_SRC" ]] || { echo "missing KERNEL_SRC: $KERNEL_SRC" >&2; exit 1; }
[[ -f "$FEATURE_FRAGMENT" ]] || { echo "missing feature fragment" >&2; exit 1; }

# A stale checkout must not carry any variant of the deprecated
# "rejected/unavailable; continuing" compatibility hacks, or this
# candidate's diagnostics would be silently false.
if grep -q "rejected; continuing\|mrr-lpass-preconfigured\|unavailable; continuing" \
  "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" 2>/dev/null; then
  echo "error: $KERNEL_SRC q6afe.c still carries a deprecated swallow-hack." >&2
  echo "restore it first: git -C \"$KERNEL_SRC\" checkout -- sound/soc/qcom/qdsp6/q6afe.c" >&2
  exit 1
fi

SKIP_MRR_AUDIO_TIMEOUT_PATCHES=1 bash "$ROOT/scripts/apply-kernel-patches.sh"

# The ready/vote fix must be in the tree before building; fail loudly if the
# patch silently did not apply.
grep -q "vote_client_handle" "$KERNEL_SRC/sound/soc/qcom/qdsp6/q6afe.c" || {
  echo "error: 0013-q6afe-adsp-ready-vote.patch is not applied in $KERNEL_SRC" >&2
  exit 1
}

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
MODULE_SRC="$KBUILD_OUTPUT/mrr-v69-module"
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
  echo 'v69 build did not produce Image, DTB and machine module' >&2; exit 1;
}
mkdir -p "$OUTDIR"
cp -f "$IMAGE" "$OUTDIR/Image-mrr-w29"
gzip -9 -c "$IMAGE" > "$OUTDIR/Image-mrr-w29.gz"
cp -f "$DTB" "$OUTDIR/$DTB_NAME"
cp -f "$MODULE" "$OUTDIR/"
cp -f "$cfg" "$OUTDIR/kernel.config"
sha256sum "$OUTDIR/Image-mrr-w29" "$OUTDIR/$DTB_NAME" "$OUTDIR/snd-soc-mrr-kona.ko" > "$OUTDIR/SHA256SUMS"
cat > "$OUTDIR/STATUS.txt" <<'EOF'
v69 q6afe ready/vote diagnostic candidate (build only; not flashed).

Single variable versus v57: q6afe.c carries 0013-q6afe-adsp-ready-vote.patch
(wait for ADSP ready before probing; wake vote waiters on DSP rejection with
the real firmware status; return the client handle; empty-payload vote
responses fail fast).  The deprecated 0008-0012 "swallow the rejection"
patches are retired in patches/deprecated/ and are not applied.

Expected diagnostics on the tablet:
  - no more 3 s gaps between vote attempts and no -110 from a vote that was
    actually rejected;
  - either votes succeed (SoundWire macros probe further) or the real DSP
    status is printed and probing stops there.
EOF
echo "v69 build-only candidate ready: $OUTDIR"
