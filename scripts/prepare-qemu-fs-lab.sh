#!/usr/bin/env bash
# Build a host-only, new test filesystem. Never takes a block-device argument.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAB=/home/whyyds/mrr-fs-roundtrip-lab
test ! -e "$LAB"
mkdir -p "$LAB/root/modules"
tar -xzf /home/whyyds/mrr-desktop-build/downloads/alpine-minirootfs-3.22.1-aarch64.tar.gz -C "$LAB/root"
cp "$ROOT/scripts/qemu-fs-roundtrip-init.sh" "$LAB/root/init"
chmod 755 "$LAB/root/init"
cp /home/whyyds/mrr-fsck-build-root/root/huawei-f2fs-tools/fsck/fsck.f2fs "$LAB/root/sbin/"
cp /home/whyyds/mrr-desktop-build/root/sbin/dmsetup "$LAB/root/sbin/"
cp -L /home/whyyds/mrr-desktop-build/root/usr/lib/libdevmapper.so.1.02 "$LAB/root/usr/lib/"
cp /home/whyyds/matepad-linux-kernel/drivers/md/dm-mod.ko "$LAB/root/modules/"
cp /home/whyyds/matepad-linux-kernel/fs/quota/{quota_tree,quota_v2}.ko "$LAB/root/modules/"
cp "$ROOT/out/desktop-v1/f2fs_mrr_cow-r2.ko" "$LAB/root/modules/f2fs_mrr_cow.ko"
aarch64-linux-gnu-gcc -static -Os -Wall -Wextra -Werror \
    "$ROOT/scripts/qemu-fs-metadata.c" -o "$LAB/root/sbin/mrr-fs-metadata"
(cd "$LAB/root" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -1 > "$LAB/initramfs.img"
# Create inside the build chroot so the unchanged ARM64 vendor formatter runs.
fixture=/home/whyyds/mrr-fsck-build-root/root/mrr-fs-fixture-base.img
test ! -e "$fixture"
truncate -s 1G "$fixture"
chroot /home/whyyds/mrr-fsck-build-root /root/huawei-f2fs-tools/mkfs/mkfs.f2fs \
    -t 0 -w 4096 -U f9cc368c-cfb2-41df-8948-cd34b2e739da \
    -g android /root/mrr-fs-fixture-base.img
cp --sparse=always "$fixture" "$LAB/base.img"
sha256sum "$LAB/base.img" > "$LAB/base.sha256"
echo "Prepared synthetic VM fixture in $LAB"
