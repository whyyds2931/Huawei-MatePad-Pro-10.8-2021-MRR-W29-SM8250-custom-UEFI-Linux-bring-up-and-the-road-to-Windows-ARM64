#!/usr/bin/env bash
# Populate a new host regular file; never formats any tablet partition.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK=/home/whyyds/mrr-desktop-image-v2
OUT="$ROOT/out/desktop-v2"
test "$EUID" = 0
test ! -e "$WORK"
mkdir -p "$WORK/root"
tar -xzf "$OUT/alpine-xfce-touch-aarch64.tar.gz" -C "$WORK/root"
cp "$ROOT/scripts/configure-desktop-touch.sh" "$WORK/root/usr/local/bin/mrr-configure-touch"
chmod 755 "$WORK/root/usr/local/bin/mrr-configure-touch"
cp "$WORK/root/usr/share/zoneinfo/Asia/Shanghai" "$WORK/root/etc/localtime"
echo Asia/Shanghai > "$WORK/root/etc/timezone"
echo MRR_DESKTOP_IMAGE_V1 > "$WORK/root/etc/mrr-desktop-image"
truncate -s 16G "$WORK/desktop.img"
mkfs.ext4 -q -F -b 4096 -L MRR_DESKTOP -m 1 -U fe4a3f40-8676-45c7-b54e-cbc3c0760bb8 \
    -O '^metadata_csum_seed' \
    -E lazy_itable_init=0,lazy_journal_init=0 \
    -d "$WORK/root" "$WORK/desktop.img"
e2fsck -fn "$WORK/desktop.img"
sha256sum "$WORK/desktop.img" > "$OUT/desktop-image.sha256"
gzip -n -1 -c "$WORK/desktop.img" > "$OUT/desktop-16g.img.gz"
sha256sum "$OUT/desktop-16g.img.gz" > "$OUT/desktop-image-gzip.sha256"
dumpe2fs -h "$WORK/desktop.img" > "$OUT/desktop-image-info.txt"
echo 'Host image ready; no tablet writes performed'
