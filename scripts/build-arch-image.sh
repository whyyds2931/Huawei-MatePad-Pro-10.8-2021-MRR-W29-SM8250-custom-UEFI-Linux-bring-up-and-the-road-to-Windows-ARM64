#!/usr/bin/env bash
# Build a sparse ext4 image from the Arch ARM rootfs, without root.
#
#   scripts/build-arch-image.sh [rootfs.tar.gz]
#
#   ARCH_STAGE=base|desktop   which rootfs to pack (default base)
#
# The filesystem is populated directly by mke2fs -d, so no loop device and
# no mount are involved.  Every parameter comes from config/arch-image.conf.
set -euo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF="$ROOT/config/arch-image.conf"
# shellcheck disable=SC1090
. "$CONF"

STAGE="${ARCH_STAGE:-base}"
case "$STAGE" in
    base|desktop) ;;
    *) echo "error: ARCH_STAGE must be base or desktop (got '$STAGE')" >&2; exit 2 ;;
esac

ARCH_WORK="${ARCH_WORK:-$HOME/mrr-arch-build}"
ARCH_OUT="${ARCH_OUT:-$ROOT/out/arch-v1}"
ROOTFS_TAR="${1:-$ARCH_OUT/arch-$STAGE-rootfs.tar.gz}"
IMG_NAME="${ARCH_IMAGE_NAME:-arch-root.img}"
# The desktop variant must not overwrite the verified minimal image in the
# artifact directory.  On the device both are installed under the name that
# config/arch-image.conf and the initramfs agree on (arch-root.img); only the
# local artifact name differs.
if [ "$STAGE" = desktop ]; then
    IMG_NAME=arch-desktop-root.img
fi

# ---------------------------------------------------------------------------
# Outer stage
# ---------------------------------------------------------------------------
if [ "${MRR_ARCH_IN_NS:-0}" != 1 ]; then
    [ -f "$ROOTFS_TAR" ] || { echo "error: rootfs archive not found: $ROOTFS_TAR" >&2; exit 1; }
    mkdir -p "$ARCH_WORK" "$ARCH_OUT"
    MRR_ARCH_IN_NS=1 ARCH_WORK="$ARCH_WORK" ROOTFS_TAR="$ROOTFS_TAR" CONF="$CONF" \
        IMG_NAME="$IMG_NAME" STAGE="$STAGE" \
        unshare -r --map-root-user --mount --pid --fork --propagation private \
        bash "${BASH_SOURCE[0]}" "$ROOTFS_TAR"

    for f in "$IMG_NAME.gz" "$IMG_NAME.sha256" "$IMG_NAME.manifest.txt" "$IMG_NAME.fsck.txt"; do
        [ -f "$ARCH_WORK/artifacts/$f" ] || { echo "error: missing $f" >&2; exit 1; }
        cp -f "$ARCH_WORK/artifacts/$f" "$ARCH_OUT/$f"
    done
    echo '== image artifacts =='
    echo '   (the uncompressed .img stays in the build directory: a 16 GiB sparse'
    echo '    file does not survive a copy onto NTFS, and the device installer'
    echo '    consumes the .gz anyway)'
    ls -las "$ARCH_OUT" | grep -E "$IMG_NAME"
    exit 0
fi

# ---------------------------------------------------------------------------
# Inner stage (namespace root): extract + mke2fs -d
# ---------------------------------------------------------------------------
ART="$ARCH_WORK/artifacts"
TREE="$ARCH_WORK/image-tree"
IMG="$ART/$IMG_NAME"
mkdir -p "$ART"

say() { printf '\n=== %s ===\n' "$*"; }

rm -rf "$TREE"
mkdir -p "$TREE"
say "extracting $ROOTFS_TAR"
tar -xzpf "$ROOTFS_TAR" -C "$TREE" --no-same-owner
# Build-time bookkeeping from the rootfs stage must not reach the filesystem.
rm -f "$TREE/.extracted"

SIZE="${ARCH_IMAGE_SIZE:-16GiB}"
case "$SIZE" in
    *GiB) SIZE_BYTES=$((${SIZE%GiB} * 1024 * 1024 * 1024)) ;;
    *MiB) SIZE_BYTES=$((${SIZE%MiB} * 1024 * 1024)) ;;
    *) echo "error: ARCH_IMAGE_SIZE must end in GiB or MiB" >&2; exit 1 ;;
esac
# mke2fs' trailing size argument is a BLOCK count for the chosen block size,
# not a byte count and not a sector count.  Passing sectors produced a 128 GiB
# filesystem for a 16 GiB request, so both values are computed explicitly and
# asserted after mkfs.
BLOCK_SIZE=4096
BLOCKS=$((SIZE_BYTES / BLOCK_SIZE))
SECTORS=$((SIZE_BYTES / 512))
[ $((BLOCKS * BLOCK_SIZE)) = "$SIZE_BYTES" ] || { echo 'error: size must be a multiple of 4096' >&2; exit 1; }

say "creating sparse image: $IMG ($SIZE = $BLOCKS blocks of $BLOCK_SIZE, $SECTORS sectors)"
rm -f "$IMG"
# A sparse file keeps the F2FS backing store nearly untouched until blocks are
# actually written — the same property the validated desktop.img relies on.
truncate -s "$SIZE_BYTES" "$IMG"

# -d populates from the tree; -m 1 keeps only 1% reserved for a data-only image.
mke2fs -q -F -t ext4 -b "$BLOCK_SIZE" \
    -L "${ARCH_FS_LABEL:-ARCHROOT}" \
    -U "${ARCH_FS_UUID}" \
    -m 1 \
    -O sparse_super,large_file,huge_file,dir_nlink,extra_isize,metadata_csum,64bit \
    -E root_owner=0:0,nodiscard,lazy_itable_init=1,lazy_journal_init=1 \
    -d "$TREE" "$IMG" "$BLOCKS"

# Hard assertion: the filesystem and the file must both be exactly the
# configured size, otherwise the device-side size checks will reject it.
FS_BLOCKS=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
FS_BSIZE=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block size:[[:space:]]*//p')
FILE_BYTES=$(stat -c %s "$IMG")
[ "$FS_BSIZE" = "$BLOCK_SIZE" ] || { echo "error: block size $FS_BSIZE != $BLOCK_SIZE" >&2; exit 1; }
[ $((FS_BLOCKS * FS_BSIZE)) = "$SIZE_BYTES" ] ||
    { echo "error: filesystem is $((FS_BLOCKS * FS_BSIZE)) bytes, expected $SIZE_BYTES" >&2; exit 1; }
[ "$FILE_BYTES" = "$SIZE_BYTES" ] ||
    { echo "error: file is $FILE_BYTES bytes, expected $SIZE_BYTES" >&2; exit 1; }
echo "size assertion: $FS_BLOCKS blocks x $FS_BSIZE = $FILE_BYTES bytes"

say 'filesystem summary'
dumpe2fs -h "$IMG" 2>/dev/null | grep -E 'Filesystem volume name|Filesystem UUID|Block count|Free blocks|Reserved block count|Filesystem state|Filesystem features' || true

say 'offline fsck (read-only, no repair)'
if e2fsck -fn "$IMG" > "$IMG.fsck.txt" 2>&1; then
    echo 'e2fsck -fn: clean'
else
    echo 'e2fsck -fn reported problems:'
    cat "$IMG.fsck.txt"
    exit 1
fi
tail -4 "$IMG.fsck.txt"

say 'spot-checking the image contents'
check() {
    if debugfs -R "stat $1" "$IMG" 2>/dev/null | grep -q 'Inode:'; then
        echo "  ok   $1"
    else
        echo "  MISS $1"; MISSING=1
    fi
}
MISSING=0
for p in /sbin/init /usr/lib/systemd/systemd /etc/os-release /etc/mrr-arch-image \
         /etc/fstab /usr/bin/pacman /usr/lib/systemd/system/multi-user.target \
         /usr/lib/systemd/system/NetworkManager.service \
         /etc/systemd/system/getty.target.wants/getty@tty1.service; do
    check "$p"
done
if [ "$STAGE" = desktop ]; then
    for p in /usr/bin/weston /usr/bin/kwin_wayland \
             /usr/local/bin/mrr-desktop-mode /etc/xdg/weston/weston.ini; do
        check "$p"
    done
fi
[ "$MISSING" = 0 ] || { echo 'error: required paths missing from image' >&2; exit 1; }

marker=$(debugfs -R "cat /etc/mrr-arch-image" "$IMG" 2>/dev/null | head -1)
echo "  marker: $marker"

# Apparent vs. allocated size: the sparse property is what makes the image
# affordable on Huawei userdata.
APPARENT=$(stat -c %s "$IMG")
ALLOCATED=$(du -h "$IMG" | cut -f1)
USED=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Block count:[[:space:]]*//p')
FREE=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Free blocks:[[:space:]]*//p')
INODES=$(dumpe2fs -h "$IMG" 2>/dev/null | sed -n 's/^Inode count:[[:space:]]*//p')

{
    echo "image: $IMG_NAME"
    echo "stage: $STAGE"
    echo "rootfs: $(basename "$ROOTFS_TAR")"
    echo "built: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "logical size: $SIZE ($SIZE_BYTES bytes, $BLOCKS blocks of $BLOCK_SIZE)"
    echo "apparent size (stat): $APPARENT bytes"
    echo "allocated size on this host fs: $ALLOCATED"
    echo "label: ${ARCH_FS_LABEL:-ARCHROOT}"
    echo "uuid: ${ARCH_FS_UUID}"
    echo "marker: $marker"
    echo "blocks: total=$USED free=$FREE inodes=$INODES"
    echo "fsck: clean (e2fsck -fn)"
} > "$ART/$IMG_NAME.manifest.txt"
cat "$ART/$IMG_NAME.manifest.txt"

say 'hashing the uncompressed image (the device installer verifies this value)'
( cd "$ART" && sha256sum "$IMG_NAME" > "$IMG_NAME.sha256" )
cat "$ART/$IMG_NAME.sha256"

say 'compressing for transfer (gzip; the sparse .img stays for local checks)'
gzip -9 -k -f "$IMG"
ls -las "$ART"
echo 'done'
