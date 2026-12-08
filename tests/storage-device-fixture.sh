#!/bin/bash
# Isolated tiny fixture in the verified outer filesystem; never the live root.
set -euo pipefail
outer=/run/mrr-storage/userdata
mountpoint -q "$outer"
test "$(findmnt -n -o FSTYPE "$outer")" = mrr_f2fs_userdata
work="$outer/mrr-linux/storage-fixture-20261206"
test ! -e "$work"
mkdir -m700 "$work"
mkdir "$work/mrr-linux"
image="$work/mrr-linux/arch-root.img"
truncate -s 64M "$image"
mkfs.ext4 -q -F -L ARCHROOT -U 2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60 "$image"
dd if=/dev/urandom of=/tmp/mrr-storage-sentinel bs=128K count=1 status=none
debugfs -w -R 'write /tmp/mrr-storage-sentinel /sentinel' "$image"
export MRR_TEST_RESERVE=67108864 MRR_TEST_HEADROOM=67108864
/tmp/mrr-storage-test request --root "$work" 100663296
/tmp/mrr-storage-test apply --root "$work"
/tmp/mrr-storage-test status --root "$work"
debugfs -R 'dump /sentinel /tmp/mrr-storage-sentinel-after' "$image"
cmp /tmp/mrr-storage-sentinel /tmp/mrr-storage-sentinel-after
e2fsck -fn "$image"
mkdir -p /run/mrr-storage-fixture-check
mount -o loop,ro "$image" /run/mrr-storage-fixture-check
cmp /tmp/mrr-storage-sentinel /run/mrr-storage-fixture-check/sentinel
umount /run/mrr-storage-fixture-check
echo MRR_STORAGE_DEVICE_FIXTURE_PASS
