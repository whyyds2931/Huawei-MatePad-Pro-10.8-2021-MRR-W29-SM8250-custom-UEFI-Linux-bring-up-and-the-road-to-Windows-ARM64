#!/usr/bin/env bash
# Shared build settings.  Override any variable from the environment.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ARCH="${ARCH:-arm64}"
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
# Linux kernel has case-colliding paths (for example xt_MARK.h/xt_mark.h),
# which cannot coexist on a Windows-mounted WSL filesystem.  Keep the source
# tree in the WSL ext4 home by default when the project itself is under /mnt.
if [[ -n "${KERNEL_SRC:-}" ]]; then
  export KERNEL_SRC
elif [[ "${WSL_INTEROP:-}" != "" && "$ROOT" == /mnt/* ]]; then
  export KERNEL_SRC="${HOME}/matepad-linux-kernel"
else
  export KERNEL_SRC="$ROOT/linux"
fi
if [[ -n "${WSL_INTEROP:-}" && "$ROOT" == /mnt/* ]]; then
  export KBUILD_OUTPUT="${KBUILD_OUTPUT:-${HOME}/matepad-linux-build}"
else
  export KBUILD_OUTPUT="${KBUILD_OUTPUT:-$ROOT/out/kernel}"
fi
export OUT="${OUT:-$ROOT/out}"
export DTB_NAME="${DTB_NAME:-sm8250-huawei-mrr-w29-bringup.dtb}"
export KERNEL_URL="${KERNEL_URL:-https://gitlab.nura.eco/soc/qualcomm-sm8250/linux.git}"
export KERNEL_MIRROR_URL="${KERNEL_MIRROR_URL:-https://gitlab.nura.eco/soc/qualcomm-sm8250/linux.git}"
export KERNEL_REF="${KERNEL_REF:-7.2.0}"
export PATH="${HOME:-}/.local/bin:$PATH"
