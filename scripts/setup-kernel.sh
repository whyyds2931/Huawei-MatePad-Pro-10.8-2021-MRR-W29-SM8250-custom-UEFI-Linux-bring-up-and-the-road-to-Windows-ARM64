#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

if [[ -d "$KERNEL_SRC/.git" && -f "$KERNEL_SRC/Makefile" && -d "$KERNEL_SRC/arch/arm64" ]]; then
  echo "kernel already exists: $KERNEL_SRC"
  git -C "$KERNEL_SRC" describe --tags --always 2>/dev/null || true
  exit 0
fi

if [[ -e "$KERNEL_SRC" ]]; then
  echo "warning: incomplete kernel checkout; removing $KERNEL_SRC" >&2
  rm -rf "$KERNEL_SRC"
fi

command -v git >/dev/null || { echo "error: git is required" >&2; exit 1; }
mkdir -p "$(dirname "$KERNEL_SRC")"
echo "==> cloning $KERNEL_URL ($KERNEL_REF)"
if ! git clone --depth 1 --filter=blob:none --branch "$KERNEL_REF" "$KERNEL_URL" "$KERNEL_SRC"; then
  echo "warning: primary clone failed; retrying the maintained mirror" >&2
  rm -rf "$KERNEL_SRC"
  git clone --depth 1 --filter=blob:none --branch "$KERNEL_REF" \
    "${KERNEL_MIRROR_URL:-https://gitlab.nura.eco/soc/qualcomm-sm8250/linux.git}" \
    "$KERNEL_SRC"
fi
[[ -f "$KERNEL_SRC/Makefile" && -d "$KERNEL_SRC/arch/arm64" ]] || {
  echo "error: kernel checkout is incomplete: $KERNEL_SRC" >&2
  exit 1
}
echo "==> kernel source ready: $KERNEL_SRC"
