#!/usr/bin/env bash
# Refresh only the fixed host VM lab; never accesses tablet block devices.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAB=/home/whyyds/mrr-fs-roundtrip-lab
test -f "$LAB/base.sha256"
test -x "$LAB/root/bin/busybox"
cp "$ROOT/scripts/qemu-fs-roundtrip-init.sh" "$LAB/root/init"
chmod 755 "$LAB/root/init"
cp "$ROOT/out/desktop-v1/f2fs_mrr_cow-r2.ko" "$LAB/root/modules/f2fs_mrr_cow.ko"
cp "$ROOT/out/desktop-v2/f2fs_mrr_userdata.ko" "$LAB/root/modules/"
mkdir -p "$LAB/root/fixtures"
cp "$ROOT/out/desktop-v1/cow-ext4-demo.img.gz" "$LAB/root/fixtures/ext4.img.gz"
cp "$ROOT/scripts/qemu-test-nested.sh" "$LAB/root/sbin/mrr-test-nested"
chmod 755 "$LAB/root/sbin/mrr-test-nested"
FSROOT=/home/whyyds/mrr-fsck-build-root
cp "$FSROOT/sbin/e2fsck" "$LAB/root/sbin/"
for library in libext2fs.so.2 libcom_err.so.2 libblkid.so.1 libuuid.so.1 libe2p.so.2 libeconf.so.0; do
    cp -L "$FSROOT/usr/lib/$library" "$LAB/root/usr/lib/$library"
done
aarch64-linux-gnu-gcc -static -Os -Wall -Wextra -Werror \
    "$ROOT/scripts/qemu-nested-update.c" -o "$LAB/root/sbin/mrr-nested-update"
aarch64-linux-gnu-gcc -static -Os -Wall -Wextra -Werror \
    "$ROOT/scripts/qemu-fs-metadata.c" -o "$LAB/root/sbin/mrr-fs-metadata"
(cd "$LAB/root" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -1 > "$LAB/initramfs.new"
mv "$LAB/initramfs.new" "$LAB/initramfs.img"
sha256sum "$LAB/initramfs.img" "$LAB/root/init" "$LAB/root/modules/f2fs_mrr_cow.ko"
