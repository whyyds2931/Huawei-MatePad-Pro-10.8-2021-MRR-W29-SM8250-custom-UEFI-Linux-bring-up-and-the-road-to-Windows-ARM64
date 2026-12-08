#!/usr/bin/env bash
# Make a 16 GiB ext4 desktop image from the integrated host root.
# This is a host artifact only; it never touches a tablet partition.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_ROOT="${MRR_DESKTOP_ADDONS_ROOT:-/home/whyyds/mrr-desktop-image-v3/root}"
WORK="${MRR_DESKTOP_IMAGE_WORK:-/home/whyyds/mrr-desktop-image-v3-build}"
OUT="${MRR_DESKTOP_IMAGE_OUT:-$ROOT/out/desktop-v3}"
[[ $EUID == 0 ]] || { echo 'Run as root in WSL' >&2; exit 1; }
[[ -d "$SOURCE_ROOT" ]] || { echo "missing integrated root: $SOURCE_ROOT" >&2; exit 1; }
[[ ! -e "$WORK" ]] || { echo "work directory exists: $WORK" >&2; exit 1; }
mkdir -p "$WORK" "$OUT"
image="$WORK/desktop.img"
truncate -s 16G "$image"
mkfs.ext4 -q -F -b 4096 -L MRR_DESKTOP -m 1 \
    -U fe4a3f40-8676-45c7-b54e-cbc3c0760bb8 \
    -O '^metadata_csum_seed' -E lazy_itable_init=0,lazy_journal_init=0 \
    -d "$SOURCE_ROOT" "$image"
e2fsck -fn "$image" > "$OUT/desktop-image.fsck.txt"
gzip -n -1 -c "$image" > "$OUT/desktop-16g.img.gz"
sha256sum "$image" > "$OUT/desktop-image.sha256"
sha256sum "$OUT/desktop-16g.img.gz" > "$OUT/desktop-image-gzip.sha256"
du -sh "$image" "$OUT/desktop-16g.img.gz"
echo "integrated desktop image: $OUT/desktop-16g.img.gz"
