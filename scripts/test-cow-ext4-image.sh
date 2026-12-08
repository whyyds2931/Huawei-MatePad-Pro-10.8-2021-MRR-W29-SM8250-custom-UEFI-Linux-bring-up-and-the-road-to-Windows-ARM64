#!/bin/sh
# A small Linux image nested in a Huawei F2FS *snapshot*, never real userdata.
set -eu
base=/run/mrr-userdata-cow
target="$base/mount"
test "$(blockdev --getro /dev/sda41)" = 1
test "$(cat /sys/block/dm-0/dm/name)" = mrr-userdata-cow
mount -t mrr_f2fs_cow -o rw,disable_roll_forward,nodiscard,background_gc=off /dev/mapper/mrr-userdata-cow "$target"
test ! -e "$target/mrr-linux-cow-test/rootfs.img"
gzip -dc /run/cow-ext4-demo.img.gz > "$target/mrr-linux-cow-test/rootfs.img"
sync
loop=$(losetup -f)
losetup "$loop" "$target/mrr-linux-cow-test/rootfs.img"
mkdir "$base/ext4"
mount -t ext4 -o rw,nodiscard "$loop" "$base/ext4"
mkdir "$base/ext4/home"
dd if=/dev/urandom of="$base/ext4/home/user-data.bin" bs=1M count=8 conv=fsync
sha256sum "$base/ext4/home/user-data.bin" > "$base/ext4-expected.sha256"
umount "$base/ext4"
losetup -d "$loop"
sync
umount "$target"
mount -t mrr_f2fs_cow -o ro,norecovery,nodiscard /dev/mapper/mrr-userdata-cow "$target"
loop=$(losetup -f)
losetup -r "$loop" "$target/mrr-linux-cow-test/rootfs.img"
mount -t ext4 -o ro,noload "$loop" "$base/ext4"
sha256sum -c "$base/ext4-expected.sha256"
umount "$base/ext4"
losetup -d "$loop"
umount "$target"
dd if=/dev/sda41 of="$base/origin-metadata-final" bs=4096 count=1536
cmp "$base/origin-metadata-before" "$base/origin-metadata-final"
test "$(blockdev --getro /dev/sda41)" = 1
/bin/busybox chroot /run/mrr-desktop /sbin/dmsetup status mrr-userdata-cow
printf 'PASS ext4 image in Huawei F2FS COW: nested unmount/remount, file SHA256 matched\n'
