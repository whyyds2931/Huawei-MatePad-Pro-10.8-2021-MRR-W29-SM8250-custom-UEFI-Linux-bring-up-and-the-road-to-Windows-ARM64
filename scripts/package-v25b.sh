#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
V102="$ROOT/out/v102-speaker-fixed/work/root"
[ -d "$V102" ] || { echo "missing v102 root $V102" >&2; exit 1; }
[ -f "$V102/lib/modules/mrr_rt8555.ko" ] || { echo "missing mrr_rt8555.ko in v102 root" >&2; exit 1; }

RUNSH="$V102/bin/run-v102-speaker-test.sh"
grep -q 'insmod /lib/modules/mrr_rt8555.ko' "$RUNSH" 2>/dev/null || \
  sed -i '/--- load ---/a insmod /lib/modules/mrr_rt8555.ko || true' "$RUNSH"
echo '--- run script after edit ---'
grep -n 'mrr_rt8555' "$RUNSH" || true

TMPINIT=/tmp/initramfs-v25b.img
( cd "$V102" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > "$TMPINIT" )
ls -l "$TMPINIT"

NEW_IMAGE=/home/whyyds/mrr-backlight-build/arch/arm64/boot/Image \
RAMDISK="$TMPINIT" \
PKG_NAME=arch-disp-v25b \
bash "$ROOT/scripts/package-v25-audio.sh"
