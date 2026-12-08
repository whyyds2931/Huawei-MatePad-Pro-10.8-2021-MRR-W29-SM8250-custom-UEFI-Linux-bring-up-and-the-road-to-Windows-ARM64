#!/bin/sh
# One-time installation into a NEW directory, preserving existing partitions.
# User explicitly declined a full userdata backup. Never formats userdata.
set -eu
expected=$1
test "${#expected}" = 64
case "$expected" in *[!0-9a-f]*) exit 2 ;; esac
device=/dev/sda41
readonly=/run/android-data-ro
target=/run/android-data-rw
payload=/run/mrr-desktop16.img.gz
test -f "$payload"
test "$(blockdev --getro "$device")" = 1
test "$(blockdev --getsize64 "$device")" = 112373792768
test "$(cat /sys/class/block/sda41/start)" = 26062848
blkid "$device" | grep -F 'UUID="92975890-18a5-4724-917a-ef4ca85f99af"'
grep -F 'huawei,mrr-w29-va' /proc/device-tree/compatible >/dev/null
mountpoint -q "$readonly"
test ! -e "$readonly/mrr-linux"
test "$(df -k "$readonly" | tail -n 1 | awk '{print $4}')" -gt 20971520
test -x /run/mrr-storage-label
mkdir -p "$target"
cleanup() {
    result=$?
    sync
    if mountpoint -q "$target"; then
        umount "$target" || { echo 'Cannot unmount userdata; keep Linux running for diagnosis'; exit 1; }
    fi
    blockdev --setro "$device"
    echo "MRR_INSTALL_EXIT:$result"
}
trap cleanup EXIT
umount "$readonly"
rmmod f2fs_mrr_userdata
insmod /run/f2fs_mrr_userdata-r1.ko enable_userdata_write=1
blockdev --setrw "$device"
mount -t mrr_f2fs_userdata -o rw,nodiscard,background_gc=off "$device" "$target"
test ! -e "$target/mrr-linux"
umask 077
mkdir -m 700 "$target/mrr-linux"
/run/mrr-storage-label set "$target/mrr-linux"
echo 'Extracting the 16 GiB desktop image into the new directory'
gzip -dc "$payload" > "$target/mrr-linux/desktop.img.partial"
test "$(stat -c %s "$target/mrr-linux/desktop.img.partial")" = 17179869184
echo 'Verifying the complete uncompressed image SHA-256'
echo "$expected  $target/mrr-linux/desktop.img.partial" | sha256sum -c -
mv "$target/mrr-linux/desktop.img.partial" "$target/mrr-linux/desktop.img"
/run/mrr-storage-label set "$target/mrr-linux/desktop.img"
sync
umount "$target"
blockdev --setro "$device"
echo 'Checking userdata with original Huawei fsck in dry-run mode'
/bin/busybox chroot /run/mrr-desktop /sbin/fsck.f2fs --dry-run "$device" > /run/userdata-after-install-fsck.txt 2>&1
tail -n 17 /run/userdata-after-install-fsck.txt
rmmod f2fs_mrr_userdata
insmod /run/f2fs_mrr_userdata-r1.ko
mount -t mrr_f2fs_userdata -o ro,norecovery,nodiscard "$device" "$readonly"
test -f "$readonly/mrr-linux/desktop.img"
echo MRR_DESKTOP_IMAGE_INSTALLED
