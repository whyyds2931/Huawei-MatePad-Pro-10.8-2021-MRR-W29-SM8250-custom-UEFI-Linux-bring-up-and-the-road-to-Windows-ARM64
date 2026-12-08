#!/bin/sh
# Build a RAM-resident shutdown environment before switch_root removes initramfs.
set -eu
test -x /bin/busybox
test -x /opt/mrr-tools/lib/ld-linux-aarch64.so.1
test -x /opt/mrr-tools/bin/systemd-shutdown
test -x /opt/mrr-tools/bin/umount
test -f /bin/mrr-storage-shutdown
mkdir -p /run/initramfs/bin /run/initramfs/lib /run/initramfs/opt /run/initramfs/etc
cp /bin/busybox /run/initramfs/bin/busybox
# The accepted Alpine busybox is dynamically linked against musl. Preserve
# both names as regular files so /bin/sh still works after the old root is gone.
cp -L /lib/ld-musl-aarch64.so.1 /run/initramfs/lib/ld-musl-aarch64.so.1
cp -L /lib/libc.musl-aarch64.so.1 /run/initramfs/lib/libc.musl-aarch64.so.1
ln -sf busybox /run/initramfs/bin/sh
cp -a /opt/mrr-tools /run/initramfs/opt/
cp /bin/mrr-storage-shutdown /run/initramfs/shutdown
chmod 0755 /run/initramfs/shutdown
printf 'NAME="MRR storage shutdown"\n' > /run/initramfs/etc/initrd-release
# systemd-shutdown excludes /run/initramfs and its children from unmounting.
# Without this anchor it would hide userdata before our shutdown script runs.
cp /run/mrr-storage/root-loop /run/initramfs/etc/mrr-storage-loop
cp /run/mrr-storage/outer-device /run/initramfs/etc/mrr-storage-device
mkdir -p /run/initramfs/userdata-anchor
mount --bind /run/mrr-storage/userdata /run/initramfs/userdata-anchor
# This executable satisfies the existing mkinitcpio shutdown generator condition.
test -x /run/initramfs/shutdown
