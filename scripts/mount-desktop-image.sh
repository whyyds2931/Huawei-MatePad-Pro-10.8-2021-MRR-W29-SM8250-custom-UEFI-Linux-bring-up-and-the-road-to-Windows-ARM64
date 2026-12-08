#!/bin/sh
# Mount the installed desktop; never creates filesystems or overwrites files.
set -eu
device=${MRR_USERDATA_DEVICE:-}
outer=/run/android-data-rw
root=/run/mrr-desktop-image
module=/lib/modules/f2fs_mrr_userdata.ko
[ -f "$module" ] || module=/run/f2fs_mrr_userdata-r1.ko
ro_module=/lib/modules/f2fs_mrr_ro.ko
[ -f "$ro_module" ] || ro_module=/run/f2fs_mrr_ro-r3.ko

fail() {
    msg=$1
    echo "$msg" > /run/desktop-failure.txt
    echo "MRR desktop: $msg" > /dev/console 2>/dev/null || true
    exit 1
}

# UFS enumeration is not stable across Huawei ABL boots.  The old sda41
# shortcut made the desktop silently fall back to the diagnostic shell when
# the same physical GPT partition appeared under another block name.
find_userdata() {
    entry= device_name= partname= uuid=
    for entry in /sys/class/block/*; do
        [ -f "$entry/partition" ] || continue
        [ "$(cat "$entry/start" 2>/dev/null || echo -1)" = 26062848 ] || continue
        [ "$(cat "$entry/size" 2>/dev/null || echo -1)" = 219480064 ] || continue
        device_name=/dev/$(basename "$entry")
        [ -b "$device_name" ] || continue
        partname=$(sed -n 's/^PARTNAME=//p' "$entry/uevent" 2>/dev/null || true)
        uuid=$(blkid "$device_name" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
        if [ "$partname" = userdata ] && [ "$uuid" = 92975890-18a5-4724-917a-ef4ca85f99af ]; then
            printf '%s\n' "$device_name"
            return 0
        fi
    done
    # Some Huawei kernels omit PARTNAME from the partition uevent.  The
    # measured geometry plus UUID is still a unique, read-only identity.
    for entry in /sys/class/block/*; do
        [ -f "$entry/partition" ] || continue
        [ "$(cat "$entry/start" 2>/dev/null || echo -1)" = 26062848 ] || continue
        [ "$(cat "$entry/size" 2>/dev/null || echo -1)" = 219480064 ] || continue
        device_name=/dev/$(basename "$entry")
        [ -b "$device_name" ] || continue
        [ "$(blkid "$device_name" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')" = f9cc368c-cfb2-41df-8948-cd34b2e739da ] || continue
        printf '%s\n' "$device_name"
        return 0
    done
    return 1
}

if [ -z "$device" ]; then
    tries=0
    while [ "$tries" -lt 60 ]; do
        device=$(find_userdata || true)
        [ -n "$device" ] && break
        tries=$((tries + 1))
        sleep 1
    done
fi
[ -n "$device" ] || fail 'userdata GPT partition not found (start=26062848 size=219480064)'
[ -b "$device" ] || fail "userdata device is not a block device: $device"
[ "$(blockdev --getsize64 "$device")" = 112373792768 ] || fail "userdata size mismatch: $device"
uuid=$(blkid "$device" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
[ "$uuid" = 92975890-18a5-4724-917a-ef4ca85f99af ] || fail "userdata UUID mismatch: $device ($uuid)"
echo "userdata=$device" > /run/mrr-userdata-device
test ! -e /run/mrr-desktop.loop
mountpoint -q "$outer" && exit 1
mountpoint -q "$root" && exit 1
if mountpoint -q /run/android-data-ro; then umount /run/android-data-ro; fi
if grep -q '^f2fs_mrr_userdata ' /proc/modules; then rmmod f2fs_mrr_userdata; fi
if grep -q '^f2fs_mrr_ro ' /proc/modules; then rmmod f2fs_mrr_ro; fi
insmod "$module" enable_userdata_write=1
loop=
cleanup() {
    result=$?
    if [ "$result" != 0 ]; then
        if mountpoint -q "$root"; then umount "$root" || exit 1; fi
        if mountpoint -q /run/mrr-desktop-lower; then umount /run/mrr-desktop-lower || exit 1; fi
        if mountpoint -q /run/mrr-desktop-tmp; then umount /run/mrr-desktop-tmp || exit 1; fi
        [ -z "$loop" ] || losetup -d "$loop"
        if mountpoint -q "$outer"; then umount "$outer" || exit 1; fi
        blockdev --setro "$device"
    fi
}
trap cleanup EXIT
mkdir -p "$outer" "$root"
blockdev --setrw "$device"
# Try the identified Huawei-compatible writer first. A failed mount is not
# allowed to prevent a safe desktop: the fallback remounts real userdata
# read-only and puts all Linux writes in a RAM overlay.
# The MRR writer module already performs the safe fsync recovery needed for
# this device.  Its current build rejects the upstream
# `disable_roll_forward` option with EINVAL; keep the conservative no-discard
# and background-GC settings, but do not pass the unsupported option.
if ! mount -t mrr_f2fs_userdata -o rw,nodiscard,background_gc=off "$device" "$outer"; then
    echo 'MRR userdata RW mount failed; switching to read-only overlay (no userdata writes)' > /run/mrr-userdata-mode
    umount "$outer" 2>/dev/null || true
    blockdev --setro "$device"
    rmmod f2fs_mrr_userdata 2>/dev/null || true
    insmod "$ro_module"
    mount -t mrr_f2fs_ro -o ro,norecovery,nodiscard "$device" "$outer"
fi
test -d "$outer/mrr-linux" || fail 'mrr-linux directory missing in userdata'
test ! -L "$outer/mrr-linux" || fail 'mrr-linux is a symlink'
test -f "$outer/mrr-linux/desktop.img" || fail 'desktop.img missing from userdata/mrr-linux'
test ! -L "$outer/mrr-linux/desktop.img" || fail 'desktop.img is a symlink'
test "$(stat -c %s "$outer/mrr-linux/desktop.img")" = 17179869184 || fail 'desktop.img must be exactly 16 GiB'
loop=$(losetup -f)
if [ -e /run/mrr-userdata-mode ]; then
    losetup -r "$loop" "$outer/mrr-linux/desktop.img"
else
    losetup "$loop" "$outer/mrr-linux/desktop.img"
fi
blkid "$loop" | grep -F 'UUID="fe4a3f40-8676-45c7-b54e-cbc3c0760bb8"'
if [ -e /run/mrr-userdata-mode ]; then
    mkdir -p /run/mrr-desktop-lower /run/mrr-desktop-tmp/upper /run/mrr-desktop-tmp/work
    # The persistent image can retain a clean ext4 journal after an
    # interrupted/forced shutdown.  In the read-only userdata fallback there
    # is deliberately no write device available for journal replay; noload
    # lets ext4 expose the consistent data tree to the RAM overlay.
    # Huawei's kernel may reject one of the ext4 read-only mount flags even
    # though the image is otherwise readable.  Retry progressively with the
    # conservative options used by the validated desktop image.
    if ! mount -t ext4 -o ro,noload,nodiscard "$loop" /run/mrr-desktop-lower; then
        if ! mount -t ext4 -o ro,noload "$loop" /run/mrr-desktop-lower; then
            mount -t ext4 -o ro "$loop" /run/mrr-desktop-lower
        fi
    fi
    mount -t tmpfs -o mode=0755,size=2048m mrr-desktop-tmp /run/mrr-desktop-tmp
    mkdir -p /run/mrr-desktop-tmp/upper /run/mrr-desktop-tmp/work
    mount -t overlay overlay -o lowerdir=/run/mrr-desktop-lower,upperdir=/run/mrr-desktop-tmp/upper,workdir=/run/mrr-desktop-tmp/work "$root"
else
    mount -t ext4 -o rw,nodiscard "$loop" "$root"
    echo rw > /run/mrr-userdata-mode
fi
marker=$(cat "$root/etc/mrr-desktop-image" 2>/dev/null || true)
case "$marker" in MRR_DESKTOP_IMAGE_V1|MRR_DESKTOP_IMAGE_V3) ;; *) fail "desktop image marker invalid: $marker" ;; esac
echo "$loop" > /run/mrr-desktop.loop
echo MRR_DESKTOP_IMAGE_MOUNTED
