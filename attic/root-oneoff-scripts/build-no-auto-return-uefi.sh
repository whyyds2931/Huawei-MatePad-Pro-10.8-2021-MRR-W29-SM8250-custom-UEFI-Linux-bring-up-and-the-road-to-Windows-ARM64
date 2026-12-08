#!/usr/bin/env bash
set -euo pipefail
cd /mnt/h/matepad-linux
export OUT=/mnt/h/matepad-linux/out/stable-v1-no-auto-return-uefi
export UEFI_CLEAN_BUILD=1
bash scripts/build_uefi.sh /mnt/h/matepad-linux/out/preflash-v2/boot.img
sha256sum "$OUT/boot-uefi-v2.img"
