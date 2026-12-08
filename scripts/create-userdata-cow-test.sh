#!/bin/sh
# Only creates a writable *snapshot*, backed by a bounded RAM file.
# Never makes userdata writable. Never merges/discards to its origin.
set -eu
origin=/dev/sda41
base=/run/mrr-userdata-cow
dm() { /bin/busybox chroot /run/mrr-desktop /sbin/dmsetup "$@"; }
test "$(blockdev --getro "$origin")" = 1
test "$(blockdev --getsize64 "$origin")" = 112373792768
blkid "$origin" | grep -F 'UUID="f9cc368c-cfb2-41df-8948-cd34b2e739da"'
mkdir "$base"
dd if="$origin" of="$base/origin-metadata-before" bs=4096 count=1536
sha256sum "$base/origin-metadata-before"
# Physical origin stays read-only; release only the read-only filesystem mount.
umount /run/android-data-ro
rmmod f2fs_mrr_ro
dd if=/dev/zero of="$base/cow" bs=1M count=384
cow=$(losetup -f)
losetup "$cow" "$base/cow"
printf '%s\n' "$cow" > "$base/cow-loop"
printf '0 219480064 snapshot %s %s P 8\n' "$origin" "$cow" | dm create mrr-userdata-cow
dm mknodes mrr-userdata-cow
dm table mrr-userdata-cow
dm status mrr-userdata-cow
test "$(blockdev --getro "$origin")" = 1
mkdir "$base/mount"
printf 'COW ready; original remains read-only.\n'
