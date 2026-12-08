#!/bin/sh
# Only called by the host QEMU init after checking its fixed 1 GiB virtio disk.
set -eu
stage=$1
test "$(blockdev --getsize64 /dev/vda)" = 1073741824
test -f /mnt/returned.sha256
if [ "$stage" = mainline-nested-create ]; then
    test ! -e /mnt/desktop.img
    gzip -dc /fixtures/ext4.img.gz > /mnt/desktop.img
    sync
fi
test "$(stat -c %s /mnt/desktop.img)" = 134217728
mkdir -p /nested
loop=$(losetup -f)
losetup "$loop" /mnt/desktop.img
mount -t ext4 -o rw,nodiscard "$loop" /nested
case "$stage" in
mainline-nested-create)
    dd if=/dev/urandom of=/nested/baseline.bin bs=1M count=8 conv=fsync
    sha256sum /nested/baseline.bin > /nested/baseline.sha256
    dd if=/dev/zero bs=1M count=8 | tr '\000' A | dd of=/nested/updated.bin bs=4096 conv=fsync
    echo before-crash > /nested/settings.txt
    chown 1000:1000 /nested/baseline.bin
    chmod 640 /nested/baseline.bin
    ;;
mainline-nested-crash)
    sha256sum -c /nested/baseline.sha256
    dd if=/dev/zero bs=1M count=8 | tr '\000' Z | dd of=/nested/updated.bin bs=4096 conv=fsync
    /sbin/mrr-nested-update
    echo MRR_QEMU_CRASH_READY
    while :; do sleep 1; done
    ;;
vendor-nested-recover|mainline-nested-check)
    sha256sum -c /nested/baseline.sha256
    echo '7014ae0f2fc0fee42a440b97859207efb72ffee09d4864f7433f1bf756a17aca  /nested/updated.bin' | sha256sum -c -
    test "$(cat /nested/settings.txt)" = MRR_DESKTOP_SETTINGS_V1
    test "$(stat -c '%u:%g:%a' /nested/baseline.bin)" = 1000:1000:640
    test ! -e /nested/settings.tmp
    echo MRR_NESTED_CONTENT_PASS
    ;;
*) exit 2 ;;
esac
sync
umount /nested
e2fsck -fn "$loop"
losetup -d "$loop"
