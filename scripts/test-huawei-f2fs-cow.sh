#!/bin/sh
# Run only after create-userdata-cow-test.sh and loading the COW-only writer.
set -eu
base=/run/mrr-userdata-cow
target="$base/mount"
dm() { /bin/busybox chroot /run/mrr-desktop /sbin/dmsetup "$@"; }
test "$(blockdev --getro /dev/sda41)" = 1
test "$(cat /sys/block/dm-0/dm/name)" = mrr-userdata-cow
dm table mrr-userdata-cow | grep -x '0 219480064 snapshot 259:25 7:0 P 8'
grep -F '/dev/mapper/mrr-userdata-cow ' /proc/mounts | grep -F ' mrr_f2fs_cow rw,'
mkdir "$target/mrr-linux-cow-test"
dd if=/dev/urandom of="$target/mrr-linux-cow-test/data.bin" bs=1M count=32 conv=fsync
mv "$target/mrr-linux-cow-test/data.bin" "$target/mrr-linux-cow-test/renamed.bin"
i=0
while test "$i" -lt 128; do
    printf 'mrr cow checkpoint test %s\n' "$i" > "$target/mrr-linux-cow-test/file-$i"
    i=$((i+1))
done
sha256sum "$target/mrr-linux-cow-test/renamed.bin" > "$base/expected.sha256"
sync
dm status mrr-userdata-cow
umount "$target"
mount -t mrr_f2fs_cow -o ro,norecovery,nodiscard /dev/mapper/mrr-userdata-cow "$target"
sha256sum -c "$base/expected.sha256"
test "$(cat "$target/mrr-linux-cow-test/file-127")" = 'mrr cow checkpoint test 127'
/bin/busybox lsattr -d "$target/mrr-linux-cow-test"
umount "$target"
dd if=/dev/mapper/mrr-userdata-cow of="$base/snapshot-metadata-after" bs=4096 count=1536
dd if=/dev/sda41 of="$base/origin-metadata-after" bs=4096 count=1536
cmp "$base/origin-metadata-before" "$base/origin-metadata-after"
test "$(blockdev --getro /dev/sda41)" = 1
dm status mrr-userdata-cow
printf 'PASS snapshot file creation, rename, fsync, checkpoint and remount; original metadata unchanged\n'
