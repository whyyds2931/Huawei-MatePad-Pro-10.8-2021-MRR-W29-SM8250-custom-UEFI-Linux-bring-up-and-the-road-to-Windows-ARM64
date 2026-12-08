#!/usr/bin/env bash
# Replace the stale stable-v1 return helper with the verified permanent helper.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${NO_RETURN_OUT:-$ROOT/out/no-return-linux}"
WORK="${NO_RETURN_INITRAMFS_WORK:-/tmp/mrr-no-return-initramfs.$$}"
source "$ROOT/scripts/env.sh"
command -v "${CROSS_COMPILE}gcc" >/dev/null || { echo 'missing AArch64 cross compiler' >&2; exit 1; }
rm -rf "$WORK"
mkdir -p "$WORK"
trap 'rm -rf "$WORK"' EXIT
(cd "$WORK" && gzip -dc "$OUT/initramfs.img" | cpio -idmu --quiet)
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/diag-loop.c" -o "$WORK/bin/mrr-diag-loop"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/mrr-storage-label.c" -o "$WORK/bin/mrr-storage-label"
cp -f "$ROOT/scripts/return-harmonyos.sh" "$WORK/bin/mrr-return-harmonyos"
cp -f "$ROOT/scripts/initramfs-save-diag.sh" "$WORK/bin/mrr-save-diag"
cp -f "$ROOT/scripts/mount-desktop-image.sh" "$WORK/bin/mrr-mount-desktop"
cp -f "$ROOT/scripts/start-persistent-desktop.sh" "$WORK/bin/mrr-start-persistent"
cp -f "$ROOT/scripts/start-desktop-ram.sh" "$WORK/bin/mrr-start-desktop"
chmod 0755 "$WORK/bin/mrr-diag-loop" "$WORK/bin/mrr-storage-label" "$WORK/bin/mrr-return-harmonyos" \
  "$WORK/bin/mrr-save-diag" "$WORK/bin/mrr-mount-desktop" \
  "$WORK/bin/mrr-start-persistent" "$WORK/bin/mrr-start-desktop"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) |
  gzip -n -9 > "$OUT/initramfs.img.new"
mv -f "$OUT/initramfs.img.new" "$OUT/initramfs.img"
echo "refreshed no-return initramfs: $OUT/initramfs.img"
