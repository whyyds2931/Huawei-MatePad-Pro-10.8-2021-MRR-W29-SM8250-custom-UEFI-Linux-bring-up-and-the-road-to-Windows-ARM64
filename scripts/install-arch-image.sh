#!/bin/sh
# Install the Arch Linux ARM image into Huawei userdata from the initramfs
# diagnostic shell, next to the validated desktop.img.
#
#   install-arch-image.sh <sha256-of-uncompressed-image>
#
# Payload (pushed by the host into RAM): /run/mrr-arch.img.gz
#
# Safety rules:
#   * never formats or repartitions anything;
#   * never touches desktop.img (the Alpine/Xfce fallback);
#   * never overwrites an existing arch-root.img unless MRR_ARCH_REPLACE=1,
#     and then the old file is renamed to arch-root.img.prev, not deleted;
#   * verifies the uncompressed size and SHA-256 before renaming into place;
#   * leaves userdata read-only again, and runs Huawei's own fsck afterwards.
set -eu

expected="${1:-}"
[ "${#expected}" = 64 ] || { echo 'usage: install-arch-image.sh <sha256>' >&2; exit 2; }
case "$expected" in *[!0-9a-f]*) echo 'sha256 must be lowercase hex' >&2; exit 2 ;; esac

CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
ARCH_IMAGE_DIR=mrr-linux
ARCH_IMAGE_NAME=arch-root.img
ARCH_FS_UUID=2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60
ARCH_IMAGE_SIZE=16GiB
ARCH_RESIZE_USERDATA_RESERVE=8GiB
if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

to_bytes() {
    case "$1" in
        *GiB) echo $((${1%GiB} * 1024 * 1024 * 1024)) ;;
        *MiB) echo $((${1%MiB} * 1024 * 1024)) ;;
        *[!0-9]*) echo 'bad-size'; return 1 ;;
        *) echo "$1" ;;
    esac
}

device="${MRR_USERDATA_DEVICE:-/dev/sda41}"
readonly=/run/android-data-ro
target=/run/android-data-rw
payload="${MRR_ARCH_PAYLOAD:-/run/mrr-arch.img.gz}"
image_size=$(to_bytes "$ARCH_IMAGE_SIZE")
reserve=$(to_bytes "$ARCH_RESIZE_USERDATA_RESERVE")

log() { echo "MRR arch install: $*"; }
fail() {
    echo "MRR arch install: $*" >&2
    echo "MRR_ARCH_INSTALL_FAILED: $*"
    exit 1
}

[ -f "$payload" ] || fail "payload missing: $payload"
[ -b "$device" ] || fail "userdata device missing: $device"
[ "$(blockdev --getsize64 "$device")" = 112373792768 ] || fail 'userdata size mismatch'
blkid "$device" | grep -qF 'UUID="92975890-18a5-4724-917a-ef4ca85f99af"' || fail 'userdata UUID mismatch'
grep -qF 'huawei,mrr-w29-va' /proc/device-tree/compatible || fail 'not running on MRR-W29'

mountpoint -q "$readonly" || fail "$readonly is not mounted; run this from the diagnostic shell before the desktop starts"
mkdir -p "$target"

cleanup() {
    result=$?
    sync
    if mountpoint -q "$target"; then
        umount "$target" || { log 'cannot unmount userdata; stay in Linux to diagnose'; return 1; }
    fi
    blockdev --setro "$device" 2>/dev/null || true
    log "exit:$result"
}
trap cleanup EXIT

# --- free space -----------------------------------------------------------
if mountpoint -q "$target"; then fail "$target already mounted"; fi
umount "$readonly" || fail "cannot release $readonly"
if grep -q '^f2fs_mrr_userdata ' /proc/modules; then rmmod f2fs_mrr_userdata || true; fi
insmod "${MRR_F2FS_WRITER:-/run/f2fs_mrr_userdata-r1.ko}" enable_userdata_write=1 ||
    insmod /lib/modules/f2fs_mrr_userdata.ko enable_userdata_write=1 ||
    fail 'cannot load the userdata writer'
blockdev --setrw "$device"
mount -t mrr_f2fs_userdata -o rw,noquota,nodiscard,background_gc=off "$device" "$target" ||
    fail 'userdata read-write mount failed'

free_kb=$(df -k "$target" | tail -1 | awk '{print $4}')
need_kb=$(( (image_size + reserve) / 1024 ))
log "free=${free_kb}KiB need=${need_kb}KiB (image + ${ARCH_RESIZE_USERDATA_RESERVE} reserve)"
[ "$free_kb" -ge "$need_kb" ] || fail 'not enough free space in userdata'

dest=$target/$ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME
mkdir -p "$target/$ARCH_IMAGE_DIR"
if [ -e "$dest" ]; then
    [ "${MRR_ARCH_REPLACE:-0}" = 1 ] ||
        fail "$dest already exists; set MRR_ARCH_REPLACE=1 to keep the old one as .prev"
    log 'renaming the existing image to arch-root.img.prev'
    mv "$dest" "$dest.prev"
fi

umask 077
log 'extracting the image (this writes the whole 16 GiB into userdata)'
gzip -dc "$payload" > "$dest.partial"
size=$(stat -c %s "$dest.partial")
[ "$size" = "$image_size" ] || fail "extracted size $size != $image_size"
log 'verifying SHA-256 of the uncompressed image'
echo "$expected  $dest.partial" | sha256sum -c - || fail 'SHA-256 mismatch; nothing was renamed into place'

blkid "$dest.partial" | grep -qF "UUID=\"$ARCH_FS_UUID\"" ||
    fail "extracted image does not carry UUID $ARCH_FS_UUID"
mv "$dest.partial" "$dest"
sync
log 'image installed'

umount "$target" || fail 'cannot unmount userdata'
blockdev --setro "$device"

# Huawei's own checker is the only fsck that understands their F2FS layout.
if [ -x /run/mrr-desktop/sbin/fsck.f2fs ]; then
    log 'checking userdata with the stock Huawei fsck (dry run)'
    /bin/busybox chroot /run/mrr-desktop /sbin/fsck.f2fs --dry-run "$device" \
        > /run/userdata-after-arch-install-fsck.txt 2>&1 || true
    tail -n 10 /run/userdata-after-arch-install-fsck.txt
fi

rmmod f2fs_mrr_userdata 2>/dev/null || true
# The dedicated read-only module is built against one specific kernel release.
# When it is missing or was built for another kernel, insmod fails silently
# (the call has `|| true` semantics in the caller) and the remount then dies
# with a confusing "No such device" -- mount simply cannot resolve the fs
# type mrr_f2fs_ro.  Fall back to the writer module mounted read-only, which
# is the same path the adoption routine uses.
ro_type=mrr_f2fs_ro
if ! { insmod "${MRR_F2FS_RO:-/run/f2fs_mrr_ro-r3.ko}" 2>/dev/null ||
       insmod /lib/modules/f2fs_mrr_ro.ko 2>/dev/null; }; then
    log 'warning: f2fs_mrr_ro unavailable; using the writer module read-only'
    insmod /lib/modules/f2fs_mrr_userdata.ko enable_userdata_write=1 ||
        fail 'cannot load any f2fs module for the read-only remount'
    ro_type=mrr_f2fs_userdata
fi
if [ "$ro_type" = mrr_f2fs_ro ]; then
    mount -t mrr_f2fs_ro -o ro,norecovery,nodiscard "$device" "$readonly" ||
        fail 'cannot remount userdata read-only'
else
    mount -t mrr_f2fs_userdata -o ro,noquota,nodiscard "$device" "$readonly" ||
        fail 'cannot remount userdata read-only'
fi
[ -f "$readonly/$ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME" ] || fail 'installed image is not visible on the read-only mount'
[ -f "$readonly/$ARCH_IMAGE_DIR/desktop.img" ] || log 'warning: desktop.img is not present; the Alpine fallback may be gone'

log "installed: $ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME ($image_size)"
log 'next: mrr-arch-boot enable, then reboot'
echo MRR_ARCH_IMAGE_INSTALLED
