#!/bin/sh
# Synthetic RAM disks only. No physical device is accepted as input.
set -eu
base=/run/mrr-cow-synthetic
mkdir "$base"
dm() { /bin/busybox chroot /run/mrr-desktop /sbin/dmsetup "$@"; }
dd if=/dev/urandom of="$base/origin" bs=1M count=8
dd if=/dev/zero of="$base/cow" bs=1M count=16
before=$(sha256sum "$base/origin" | cut -d ' ' -f1)
origin=$(losetup -f)
losetup -r "$origin" "$base/origin"
cow=$(losetup -f)
losetup "$cow" "$base/cow"
test "$(blockdev --getro "$origin")" = 1
printf '0 16384 snapshot %s %s P 8\n' "$origin" "$cow" | dm create mrr-cow-synthetic
dm mknodes mrr-cow-synthetic
test "$(sha256sum /dev/mapper/mrr-cow-synthetic | cut -d ' ' -f1)" = "$before"
dd if=/dev/zero of=/dev/mapper/mrr-cow-synthetic bs=4096 count=64 conv=fsync
after=$(sha256sum "$base/origin" | cut -d ' ' -f1)
changed=$(sha256sum /dev/mapper/mrr-cow-synthetic | cut -d ' ' -f1)
test "$before" = "$after"
test "$before" != "$changed"
dm table mrr-cow-synthetic
dm status mrr-cow-synthetic
dm remove mrr-cow-synthetic
# The persistent COW map must retain writes after recreation.
printf '0 16384 snapshot %s %s P 8\n' "$origin" "$cow" | dm create mrr-cow-synthetic
dm mknodes mrr-cow-synthetic
test "$(sha256sum /dev/mapper/mrr-cow-synthetic | cut -d ' ' -f1)" = "$changed"
test "$(sha256sum "$base/origin" | cut -d ' ' -f1)" = "$before"
dm remove mrr-cow-synthetic
losetup -d "$cow"
losetup -d "$origin"
printf 'PASS origin unchanged=%s; snapshot persisted=%s\n' "$before" "$changed"
