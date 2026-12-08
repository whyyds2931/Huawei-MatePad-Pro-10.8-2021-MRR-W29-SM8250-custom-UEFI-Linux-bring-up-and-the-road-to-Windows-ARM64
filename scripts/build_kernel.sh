#!/usr/bin/env bash
# Build the MRR-W29 kernel and board DTB.
#
# The old script contained the original author's absolute macOS path and could
# not be reused on another machine.  All paths are now configured through
# scripts/env.sh, so this is usable from Linux, macOS, WSL, or a container.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=scripts/env.sh
source "$ROOT/scripts/env.sh"

JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)}"
LOG="${BUILD_LOG:-$ROOT/out/build-kernel.log}"

die() { echo "error: $*" >&2; exit 1; }

[[ -d "$KERNEL_SRC" ]] || die "kernel source missing: $KERNEL_SRC (run scripts/setup-kernel.sh)"
command -v make >/dev/null || die "make is required"
command -v dtc >/dev/null || echo "warning: dtc not found; the kernel build will report the missing dependency" >&2

bash "$ROOT/scripts/apply-kernel-patches.sh"
python3 "$ROOT/scripts/apply-mrr-audio-source.py" "$KERNEL_SRC"
"$ROOT/scripts/apply-dts.sh"
python3 "$ROOT/scripts/validate_dts.py"

mkdir -p "$(dirname "$LOG")" "$KBUILD_OUTPUT" "$OUT"
cd "$KERNEL_SRC"

if [[ ! -f "$KBUILD_OUTPUT/.config" ]]; then
  echo "==> defconfig"
  make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
fi

echo "==> merge mrr-w29.fragment"
base_fragment="${BASE_FRAGMENT:-mrr-w29.fragment}"
base_fragment_path="$base_fragment"
[[ "$base_fragment_path" = /* ]] || base_fragment_path="$ROOT/config/$base_fragment"
[[ -f "$base_fragment_path" ]] || die "base fragment missing: $base_fragment_path"
echo "==> merge base fragment: $base_fragment_path"
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KBUILD_OUTPUT" \
  "$KBUILD_OUTPUT/.config" "$base_fragment_path"
if [[ -n "${FEATURE_FRAGMENT:-}" ]]; then
  feature_path="$FEATURE_FRAGMENT"
  [[ "$feature_path" = /* ]] || feature_path="$ROOT/config/$feature_path"
  [[ -f "$feature_path" ]] || die "feature fragment missing: $feature_path"
  echo "==> merge feature fragment: $feature_path"
  "$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KBUILD_OUTPUT" \
    "$KBUILD_OUTPUT/.config" "$feature_path"
fi
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

# The native AUO panel source lives in the repository because it is not part
# of the upstream/vendor tree.  Apply it after defconfig/fragment merge so
# the helper can enable its Kconfig symbol and compile-check the wake guard.
bash "$ROOT/.scratch/apply-otm1901a.sh"

cfg="$KBUILD_OUTPUT/.config"
need_y() { grep -q "^$1=y" "$cfg" || die "$1 is not enabled after olddefconfig"; }
need_y CONFIG_ARM64_VA_BITS_39
need_y CONFIG_EFI
need_y CONFIG_EFI_STUB
need_y CONFIG_EFI_EARLYCON
need_y CONFIG_QCOM_WDT
need_y CONFIG_WATCHDOG_HANDLE_BOOT_ENABLED
need_y CONFIG_SM_GCC_8250
need_y CONFIG_PINCTRL_SM8250
need_y CONFIG_SCSI_UFS_QCOM
need_y CONFIG_PHY_QCOM_QMP_UFS
need_y CONFIG_USB_DWC3
need_y CONFIG_USB_DWC3_QCOM
need_y CONFIG_SERIAL_QCOM_GENI
need_y CONFIG_SERIAL_QCOM_GENI_CONSOLE
need_y CONFIG_DEVTMPFS
need_y CONFIG_DEVTMPFS_MOUNT
if [[ -n "${FEATURE_FRAGMENT:-}" ]]; then
  need_y CONFIG_DRM_MSM
  grep -Eq '^CONFIG_SOUND=(y|m)$' "$cfg" || die "CONFIG_SOUND is not enabled after olddefconfig"
  grep -Eq '^CONFIG_SND=(y|m)$' "$cfg" || die "CONFIG_SND is not enabled after olddefconfig"
  grep -Eq '^CONFIG_SND_SOC_SM8250=(y|m)$' "$cfg" || die "CONFIG_SND_SOC_SM8250 is not enabled after olddefconfig"
  # Audio candidates historically require TFA989X.  Non-audio feature
  # profiles may opt out rather than enabling an unrelated codec.
  if [[ "${REQUIRE_TFA989X:-1}" == "1" ]]; then
    grep -Eq '^CONFIG_SND_SOC_TFA989X=(y|m)$' "$cfg" || die "CONFIG_SND_SOC_TFA989X is not enabled after olddefconfig"
  fi
  need_y CONFIG_QCOM_APR
  need_y CONFIG_QCOM_Q6V5_ADSP
fi
grep -q '^CONFIG_KVM=y' "$cfg" && die "CONFIG_KVM is enabled; SM8250 firmware owns EL2"
grep -q '^CONFIG_INTERCONNECT_QCOM_SM8250=y' "$cfg" && \
  die "CONFIG_INTERCONNECT_QCOM_SM8250 is enabled; firmware votes are used for MRR-W29 bring-up"

echo "==> build Image + ${DTB_NAME} ($JOBS jobs)"
# Build only the board DTB we installed.  A plain `dtbs` target compiles the
# entire arm64 catalogue (thousands of unrelated boards) and is needlessly
# slow for bring-up.
DTB_TARGET="qcom/$DTB_NAME"
make O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  -j"$JOBS" Image "$DTB_TARGET" 2>&1 | tee "$LOG"

IMAGE="$KBUILD_OUTPUT/arch/arm64/boot/Image"
DTB="$KBUILD_OUTPUT/arch/arm64/boot/dts/qcom/$DTB_NAME"
[[ -s "$IMAGE" ]] || die "kernel Image was not produced"
[[ -s "$DTB" ]] || die "DTB was not produced: $DTB"
cp -f "$IMAGE" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/$DTB_NAME"
cp -f "$cfg" "$OUT/kernel.config"
# The GT7382 driver is an out-of-tree module and has a separate modpost
# pass.  Feature profiles often turn additional subsystems into built-ins;
# that makes an Image-only vmlinux.symvers unsuitable for this old module's
# duplicate-symbol check.  Keep the kernel/DTB artifact independent and let
# callers explicitly request the optional module build.
if [[ "${SKIP_EXTRA_MODULES:-0}" != "1" ]]; then
  bash "$ROOT/scripts/build-touch-module.sh"
else
  echo "==> skipping optional out-of-tree modules (SKIP_EXTRA_MODULES=1)"
fi
echo "==> done"
ls -lh "$OUT/Image-mrr-w29" "$OUT/$DTB_NAME"
