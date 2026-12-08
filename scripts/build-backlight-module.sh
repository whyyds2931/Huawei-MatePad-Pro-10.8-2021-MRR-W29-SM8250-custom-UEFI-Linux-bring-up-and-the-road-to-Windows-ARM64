#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
MOD="$KBUILD_OUTPUT/mrr-rt8555-module"
[[ -s "$KBUILD_OUTPUT/vmlinux.symvers" ]] || { echo 'Build kernel first' >&2; exit 1; }
mkdir -p "$MOD" "$OUT"
cp "$ROOT/drivers/mrr-rt8555/Makefile" "$ROOT/drivers/mrr-rt8555/mrr_rt8555.c" "$MOD/"
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  M="$MOD" KBUILD_EXTRA_SYMBOLS="$KBUILD_OUTPUT/vmlinux.symvers" W=1 modules
cp "$MOD/mrr_rt8555.ko" "$OUT/"
