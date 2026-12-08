#!/bin/sh
# QEMU fixture only: /dev/vda is a 1 GiB file, never a tablet partition.
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /run
exec </dev/console >/dev/console 2>&1
set -eu
trap 'echo MRR_STORAGE_QEMU_FAIL; poweroff -f' EXIT
test "$(cat /sys/class/block/vda/size)" = 2097152
mkdir -p /run/mrr-storage/userdata
device=/dev/vda
fstype=f2fs
case "$(uname -r)" in
7.*)
    insmod /modules/dm-mod.ko
    echo '0 2097152 linear /dev/vda 0' | dmsetup create mrr-qemu-fixture
    dmsetup mknodes mrr-qemu-fixture
    insmod /modules/f2fs_mrr_userdata.ko enable_userdata_write=1
    device=/dev/dm-0
    fstype=mrr_f2fs_userdata
    ;;
esac
mount -t "$fstype" -o rw,nodiscard,background_gc=off "$device" /run/mrr-storage/userdata
root=/run/mrr-storage/userdata
stage=$(sed -n 's/.*mrr.stage=\([^ ]*\).*/\1/p' /proc/cmdline)
export MRR_TEST_AVAILABLE=1073741824 MRR_TEST_RESERVE=67108864 MRR_TEST_HEADROOM=67108864
if [ "$stage" = recover ]; then
    rc=0
    /bin/mrr-storage-test apply --root "$root" || rc=$?
    test "$rc" = 20
    /bin/mrr-storage-test recover --root "$root"
    stage=verify
fi
if [ "$stage" = verify ]; then
    /bin/mrr-storage-test status --root "$root"
    /bin/mrr-storage-test apply --root "$root"
    mkdir /check
    mount -t ext4 -o ro,loop "$root/mrr-linux/arch-root.img" /check
    test "$(cat /check/sentinel)" = MRR_STORAGE_SENTINEL
    umount /check
    umount "$root"
    echo MRR_STORAGE_QEMU_VERIFY_PASS
    trap - EXIT
    poweroff -f
    exit
fi
mkdir -p "$root/mrr-linux"
cp /fixture.img "$root/mrr-linux/arch-root.img"
chmod 600 "$root/mrr-linux/arch-root.img"
/bin/mrr-storage-test request-backup --root "$root" 100663296
case "$stage" in
    crash-*) export MRR_STORAGE_PAUSE_AT=${stage#crash-} ;;
esac
/bin/mrr-storage-test apply --root "$root"
/bin/mrr-storage-test status --root "$root"
loop=$(losetup -f)
losetup "$loop" "$root/mrr-linux/arch-root.img"
mkdir /run/mrr-arch-root
mount -t ext4 "$loop" /run/mrr-arch-root
test "$(cat /run/mrr-arch-root/sentinel)" = MRR_STORAGE_SENTINEL
echo "$loop" >/run/mrr-arch.loop
echo "$loop" >/run/mrr-storage/root-loop
echo "$device" >/run/mrr-storage/outer-device
echo MRR_STORAGE_QEMU_GROW_PASS
trap - EXIT
exec /bin/mrr-switch-to-arch
