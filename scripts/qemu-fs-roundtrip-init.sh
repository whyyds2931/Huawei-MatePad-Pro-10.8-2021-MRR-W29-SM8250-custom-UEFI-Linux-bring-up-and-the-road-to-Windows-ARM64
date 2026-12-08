#!/bin/sh
# HOST VM ONLY: all writes are to a 1 GiB virtio fixture in a qcow2 overlay.
export PATH=/sbin:/bin:/usr/sbin:/usr/bin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /run
exec </dev/console >/dev/console 2>&1
set -eu
stage=$(sed -n 's/.*mrr.stage=\([^ ]*\).*/\1/p' /proc/cmdline)
finish() {
    result=$?
    [ "$result" = 0 ] || echo "MRR_QEMU_FAIL:$stage:$result"
    sync
    poweroff -f
    sleep 120
}
trap finish EXIT
echo "MRR_QEMU_BEGIN:$stage"
uname -a
test "$(cat /sys/class/block/vda/size)" = 2097152
test "$(blockdev --getsize64 /dev/vda)" = 1073741824
blkid /dev/vda | grep -F 'UUID="f9cc368c-cfb2-41df-8948-cd34b2e739da"'
device=/dev/vda
fstype=f2fs
case "$stage" in
mainline-*)
    insmod /modules/dm-mod.ko
    # The qcow2 overlay is the COW layer. dm-linear only provides the module's
    # explicit test-device allowlist; no tablet device is present in this VM.
    echo '0 2097152 linear /dev/vda 0' | dmsetup create mrr-qemu-fixture
    dmsetup mknodes mrr-qemu-fixture
    devnum=$(cat /sys/block/dm-0/dev)
    insmod /modules/quota_tree.ko
    insmod /modules/quota_v2.ko
    insmod /modules/f2fs_mrr_cow.ko mrr_cow_major="${devnum%:*}" mrr_cow_minor="${devnum#*:}"
    device=/dev/mapper/mrr-qemu-fixture
    fstype=mrr_f2fs_cow
    ;;
vendor-*)
    test "$(uname -r | cut -d. -f1-2)" = 4.19
    echo 1 > /proc/sys/fs/f2fs_wbopt/write_opt
    test "$(cat /proc/sys/fs/f2fs_wbopt/write_opt)" = 1
    ;;
*) exit 2 ;;
esac
mkdir -p /mnt
if [ "$stage" = mainline-userdata-guard ]; then
    rmmod f2fs_mrr_cow
    insmod /modules/f2fs_mrr_userdata.ko enable_userdata_write=1
    if mount -t mrr_f2fs_userdata -o rw "$device" /mnt; then
        echo MRR_QEMU_FAIL:unexpected-userdata-mount
        exit 1
    fi
    echo MRR_QEMU_PASS:mainline-userdata-guard
    exit 0
fi
mountopts=rw,disable_roll_forward,nodiscard,background_gc=off
case "$stage" in
vendor-recover|vendor-nested-recover) mountopts=rw,nodiscard,background_gc=off ;;
esac
mount -t "$fstype" -o "$mountopts" "$device" /mnt
case "$stage" in
mainline-nested-*|vendor-nested-*)
    /sbin/mrr-test-nested "$stage"
    sha256sum -c /mnt/vendor.sha256 > /run/check-vendor.txt
    sha256sum -c /mnt/linux.sha256 > /run/check-linux.txt
    sha256sum -c /mnt/returned.sha256
    ;;
vendor-create)
    mkdir /mnt/vendor
    i=0
    while [ "$i" -lt 128 ]; do
        printf 'Huawei vendor original file %s\n' "$i" > "/mnt/vendor/file-$i"
        i=$((i+1))
    done
    dd if=/dev/urandom of=/mnt/vendor/data.bin bs=1M count=8 conv=fsync
    chown 1000:1000 /mnt/vendor/data.bin
    chmod 640 /mnt/vendor/data.bin
    /sbin/mrr-fs-metadata create
    sha256sum /mnt/vendor/* > /mnt/vendor.sha256
    ;;
mainline-write)
    sha256sum -c /mnt/vendor.sha256 > /run/check-vendor.txt
    mkdir /mnt/linux
    dd if=/dev/urandom of=/mnt/linux/root-data.bin bs=1M count=8 conv=fsync
    chown 1000:1000 /mnt/linux/root-data.bin
    chmod 640 /mnt/linux/root-data.bin
    i=0
    while [ "$i" -lt 128 ]; do
        printf 'Mainline compatible writer file %s\n' "$i" > "/mnt/linux/file-$i"
        i=$((i+1))
    done
    sha256sum /mnt/linux/* > /mnt/linux.sha256
    ;;
vendor-return)
    sha256sum -c /mnt/vendor.sha256 > /run/check-vendor.txt
    sha256sum -c /mnt/linux.sha256 > /run/check-linux.txt
    echo 'Huawei kernel accepts and updates the mainline-written filesystem' > /mnt/returned.txt
    sha256sum /mnt/returned.txt > /mnt/returned.sha256
    ;;
mainline-return|vendor-final|vendor-recover)
    sha256sum -c /mnt/vendor.sha256 > /run/check-vendor.txt
    sha256sum -c /mnt/linux.sha256 > /run/check-linux.txt
    sha256sum -c /mnt/returned.sha256
    if [ "$stage" = vendor-recover ]; then
        test "$(cat /mnt/crash-record.txt)" = MRR_CRASH_FSYNC_RECORD_V1
        echo '7014ae0f2fc0fee42a440b97859207efb72ffee09d4864f7433f1bf756a17aca  /mnt/crash-blocks.bin' | sha256sum -c -
    fi
    ;;
mainline-crash)
    printf 'before-crash\n' > /mnt/crash-record.txt
    dd if=/dev/zero of=/mnt/crash-blocks.bin bs=1M count=8 conv=fsync
    sync
    # Exercise external data blocks as well as the inline small-file record.
    dd if=/dev/zero bs=1M count=8 | tr '\000' Z | dd of=/mnt/crash-blocks.bin bs=4096 conv=fsync
    printf 'MRR_CRASH_FSYNC_RECORD_V1\n' | dd of=/mnt/crash-record.txt conv=fsync
    echo 'MRR_QEMU_CRASH_READY'
    # Host kills QEMU here without unmount, sync, or orderly guest shutdown.
    while :; do sleep 1; done
    ;;
*) exit 2 ;;
esac
case "$stage" in
vendor-create) ;;
vendor-*) /sbin/mrr-fs-metadata vendor-check ;;
mainline-*) /sbin/mrr-fs-metadata mainline-check ;;
esac
test "$(stat -c '%u:%g:%a' /mnt/vendor/data.bin)" = 1000:1000:640
if [ "$stage" != vendor-create ]; then
    test "$(stat -c '%u:%g:%a' /mnt/linux/root-data.bin)" = 1000:1000:640
fi
sync
umount /mnt
fsck.f2fs --dry-run "$device" </dev/null
echo "MRR_QEMU_PASS:$stage"
