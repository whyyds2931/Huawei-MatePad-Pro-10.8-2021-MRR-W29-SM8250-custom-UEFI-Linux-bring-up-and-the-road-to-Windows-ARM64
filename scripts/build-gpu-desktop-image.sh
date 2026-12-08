#!/usr/bin/env bash
# Build a host-side desktop image containing the opt-in GPU damage shim.
# The output is compressed and is never written to a tablet partition.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ $EUID == 0 ]] || { echo 'Run this script as root in WSL' >&2; exit 1; }
SOURCE_ROOT="${MRR_DESKTOP_SOURCE_ROOT:-/home/whyyds/mrr-desktop-image-v2/root}"
OUT="${GPU_DESKTOP_IMAGE_OUT:-$ROOT/out/desktop-v2-gpu-full.img.gz}"
[[ -d "$SOURCE_ROOT" ]] || { echo "missing desktop root: $SOURCE_ROOT" >&2; exit 1; }
[[ -f "$SOURCE_ROOT/usr/local/lib/libmrr-simpledrm-atomic.so" ]] || {
    echo 'GPU damage shim is not staged in the desktop root' >&2
    exit 1
}
tmp=$(mktemp -d /home/mrr-gpu-image.XXXXXX)
cleanup() { rm -rf -- "$tmp"; }
trap cleanup EXIT
image="$tmp/desktop.img"
truncate -s 16G "$image"
mkfs.ext4 -q -F -b 4096 -L MRR_DESKTOP -m 1 \
    -U fe4a3f40-8676-45c7-b54e-cbc3c0760bb8 \
    -O '^metadata_csum_seed' \
    -E lazy_itable_init=0,lazy_journal_init=0 \
    -d "$SOURCE_ROOT" "$image"
e2fsck -fn "$image" > "$OUT.fsck.txt"
mkdir -p "$(dirname "$OUT")"
gzip -n -1 -c "$image" > "$OUT"
sha256sum "$OUT" > "$OUT.sha256"
printf 'image: %s\n' "$OUT"
cat "$OUT.sha256"
