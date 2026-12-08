#!/usr/bin/env bash
# Host-only filesystem interoperability kernel. NEVER flash this to the tablet.
set -euo pipefail
SOURCE=${VENDOR_QEMU_SOURCE:-/home/whyyds/mrr-vendor-kernel-src}
BUILD=${VENDOR_QEMU_BUILD:-/home/whyyds/mrr-vendor-fs-qemu-build}
mkdir -p "$BUILD"
makeargs=(-C "$SOURCE" O="$BUILD" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-
          CC=aarch64-linux-gnu-gcc PYTHON=python3 HOSTCFLAGS='-O2 -fcommon')
make "${makeargs[@]}" allnoconfig
for symbol in PRINTK BUG BLOCK BLK_DEV BLK_DEV_INITRD RD_GZIP BINFMT_ELF BINFMT_SCRIPT \
    MULTIUSER SYSVIPC FUTEX EPOLL FILE_LOCKING POSIX_TIMERS CGROUPS MEMCG CGROUP_FREEZER \
    SMP PM SUSPEND NO_HZ_IDLE HIGH_RES_TIMERS ARCH_VEXPRESS TTY SERIAL_AMBA_PL011 SERIAL_AMBA_PL011_CONSOLE \
    SPARSEMEM_VMEMMAP DEVTMPFS DEVTMPFS_MOUNT VIRTIO_MENU VIRTIO_MMIO VIRTIO_BLK \
    PROC_FS SYSFS TMPFS TMPFS_POSIX_ACL MODULES \
    HW_F2FS_FS F2FS_FS_XATTR F2FS_FS_POSIX_ACL F2FS_FS_SECURITY \
    F2FS_JOURNAL_APPEND F2FS_GRADING_SSR F2FS_STAT_FS \
    QUOTA QUOTACTL QFMT_V2 FS_ENCRYPTION FS_ENCRYPTION_ALGS FS_VERITY \
    CRYPTO_CRC32 CRYPTO_CRC32C CRYPTO_SHA256 CRYPTO_SHA512 EXT4_FS BLK_DEV_LOOP; do
    "$SOURCE/scripts/config" --file "$BUILD/.config" --enable "$symbol"
done
"$SOURCE/scripts/config" --file "$BUILD/.config" --set-val NR_CPUS 2 --disable LOCALVERSION_AUTO
make "${makeargs[@]}" olddefconfig
grep -qx 'CONFIG_HW_F2FS_FS=y' "$BUILD/.config"
grep -qx 'CONFIG_F2FS_JOURNAL_APPEND=y' "$BUILD/.config"
grep -qx 'CONFIG_VIRTIO_BLK=y' "$BUILD/.config"
make "${makeargs[@]}" -j8 Image
echo "HOST QEMU ONLY: $BUILD/arch/arm64/boot/Image"
