#!/bin/sh
# Expose an alias of the existing userdata superblock for read-only inventory.
set -eu
device=$(readlink -f /dev/disk/by-partlabel/userdata)
name=${device#/dev/}
test "$(cat /sys/class/block/$name/start)" = 26062848
test "$(cat /sys/class/block/$name/size)" = 219480064
mkdir -p /run/mrr-storage/userdata
chmod 700 /run/mrr-storage
if ! mountpoint -q /run/mrr-storage/userdata; then
    mount -t mrr_f2fs_userdata -o rw,noquota,nodiscard,background_gc=off "$device" /run/mrr-storage/userdata
fi
findmnt /run/mrr-storage/userdata
df -B1 /run/mrr-storage/userdata
stat -c '%u %a %s %i %n' /run/mrr-storage/userdata/mrr-linux /run/mrr-storage/userdata/mrr-linux/arch-root.img
