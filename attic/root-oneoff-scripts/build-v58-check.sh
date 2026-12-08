#!/usr/bin/env bash
set -e
cd /mnt/h/matepad-linux
source scripts/env.sh
printf 'ROOT=%s\nKERNEL_SRC=%s\nKBUILD_OUTPUT=%s\n' "$ROOT" "$KERNEL_SRC" "$KBUILD_OUTPUT"
ls -ld "$KERNEL_SRC" "$KBUILD_OUTPUT" 2>/dev/null || true
