#!/bin/sh
# Replace the Linux desktop image already installed in userdata.
# Boot, patch, HarmonyOS files and raw userdata outside mrr-linux are untouched.
set -eu
expected=$1
test "${#expected}" = 64
case "$expected" in *[!0-9a-f]*) exit 2 ;; esac
device=/dev/sda41
readonly=/run/android-data-ro
target=/run/android-data-rw
payload=/run/mrr-desktop16.img.gz
rw_module=/run/f2fs_mrr_userdata-r1.ko
[ -f "$rw_module" ] || rw_module=/lib/modules/f2fs_mrr_userdata.ko
ro_module=/run/f2fs_mrr_ro-r3.ko
[ -f "$ro_module" ] || ro_module=/lib/modules/f2fs_mrr_ro.ko
test -f "$payload"
test "$(blockdev --getro "$device")" = 1
test "$(blockdev --getsize64 "$device")" = 112373792768
test "$(cat /sys/class/block/sda41/start)" = 26062848
blkid "$device" | grep -F 'UUID="92975890-18a5-4724-917a-ef4ca85f99af"'
grep -F 'huawei,mrr-w29-va' /proc/device-tree/compatible >/dev/null
mountpoint -q "$readonly"
test -f "$readonly/mrr-linux/desktop.img"
test "$(df -k "$readonly" | tail -n 1 | awk '{print $4}')" -gt 41943040
test -x /run/mrr-storage-label

mkdir -p "$target"
cleanup() {
    result=$?
    sync
    if mountpoint -q "$target"; then umount "$target" || true; fi
    blockdev --setro "$device"
    echo "MRR_DESKTOP_UPDATE_EXIT:$result"
}
trap cleanup EXIT

umount "$readonly"
rmmod f2fs_mrr_ro 2>/dev/null || true
rmmod f2fs_mrr_userdata 2>/dev/null || true
insmod "$rw_module" enable_userdata_write=1
blockdev --setrw "$device"
mount -t mrr_f2fs_userdata -o rw,noquota,nodiscard,background_gc=off "$device" "$target"
test -f "$target/mrr-linux/desktop.img"
umask 077
gzip -dc "$payload" > "$target/mrr-linux/desktop.img.new"
test "$(stat -c %s "$target/mrr-linux/desktop.img.new")" = 17179869184
echo "$expected  $target/mrr-linux/desktop.img.new" | sha256sum -c -
/run/mrr-storage-label set "$target/mrr-linux/desktop.img.new"
sync
# Keep the old file until the new image has been fully decompressed and
# verified.  If the rename fails, restore it before the cleanup trap runs.
mv "$target/mrr-linux/desktop.img" "$target/mrr-linux/desktop.img.old"
if ! mv "$target/mrr-linux/desktop.img.new" "$target/mrr-linux/desktop.img"; then
    mv "$target/mrr-linux/desktop.img.old" "$target/mrr-linux/desktop.img"
    exit 1
fi
rm -f "$target/mrr-linux/desktop.img.old"
/run/mrr-storage-label set "$target/mrr-linux/desktop.img"
sync
umount "$target"
blockdev --setro "$device"
rmmod f2fs_mrr_userdata 2>/dev/null || true
insmod "$ro_module"
mount -t mrr_f2fs_ro -o ro,norecovery,nodiscard "$device" "$readonly"
test -f "$readonly/mrr-linux/desktop.img"
echo MRR_DESKTOP_IMAGE_UPDATED
