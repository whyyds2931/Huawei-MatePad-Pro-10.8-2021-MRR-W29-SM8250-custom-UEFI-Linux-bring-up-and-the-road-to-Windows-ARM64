#!/bin/bash
set -euo pipefail
test "$(id -u)" = 0
test "$(findmnt -n -o SOURCE /)" = /dev/loop0
test "$(cat /sys/class/block/loop0/size)" = 33554432
test -x /run/initramfs/shutdown
test -f /run/initramfs/etc/mrr-storage-loop
mkdir -p /var/lib/mrr-storage
test ! -e /var/lib/mrr-storage/sentinel
dd if=/dev/urandom of=/var/lib/mrr-storage/sentinel bs=128K count=1 status=none
sha256sum /var/lib/mrr-storage/sentinel /etc/fstab /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/a650_zap.mdt /usr/local/sbin/mrr-storagectl >/var/lib/mrr-storage/pre-growth.sha256
cat /var/lib/mrr-storage/pre-growth.sha256
cat /proc/consoles
mrr-storagectl plan 21474836480
mrr-storagectl request-backup 21474836480
sync
