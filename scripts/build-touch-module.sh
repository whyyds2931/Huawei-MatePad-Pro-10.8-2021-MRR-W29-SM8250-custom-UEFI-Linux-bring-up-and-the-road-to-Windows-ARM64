#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
MOD="$KBUILD_OUTPUT/mrr-gt7382-module"
[[ -s "$KBUILD_OUTPUT/vmlinux.symvers" ]] || { echo 'Build kernel first' >&2; exit 1; }
mkdir -p "$MOD" "$OUT"
cp "$ROOT/drivers/mrr-gt7382/Makefile" "$ROOT/drivers/mrr-gt7382/gt7382-frame.h" \
   "$ROOT/drivers/mrr-gt7382/mrr_gt7382.c" "$MOD/"
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" modules_prepare
# Image-only builds emit vmlinux.symvers rather than Module.symvers. All
# dependencies of this module are built-in; modpost must resolve every symbol.
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
  M="$MOD" KBUILD_EXTRA_SYMBOLS="$KBUILD_OUTPUT/vmlinux.symvers" modules
cp "$MOD/mrr_gt7382.ko" "$OUT/"
