#!/bin/sh
# Mount the installed Arch Linux ARM root image from Huawei userdata.
#
# Contract:
#   * runs the accepted offline health gate and queued storage maintenance;
#   * maintenance failure leaves the diagnostic shell available;
#   * never touches desktop.img (the validated Alpine/Xfce fallback);
#   * on any failure it leaves no loop device, no ext4 mount and no
#     half-writable userdata behind, so PID 1 can fall back to the
#     diagnostic shell.
#
# Outputs on success:
#   /run/mrr-arch-root   mount point of the Arch ext4 root
#   /run/mrr-arch.loop   loop device backing it
#   /run/mrr-arch-device userdata partition that holds the image
set -eu

CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
# Defaults mirror config/arch-image.conf; the file overrides them.
ARCH_IMAGE_DIR=mrr-linux
ARCH_IMAGE_NAME=arch-root.img
ARCH_FS_LABEL=ARCHROOT
ARCH_FS_UUID=2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60
ARCH_IMAGE_MARKER=MRR_ARCH_IMAGE_V1
ARCH_IMAGE_MIN_SIZE=8GiB
ARCH_IMAGE_MAX_SIZE=48GiB
# Huawei userdata geometry measured on MRR-W29 (LUN0 GPT).
MRR_USERDATA_START=26062848
MRR_USERDATA_SECTORS=219480064
MRR_USERDATA_BYTES=112373792768
MRR_USERDATA_UUID=92975890-18a5-4724-917a-ef4ca85f99af

if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

outer=/run/mrr-storage/userdata
root=/run/mrr-arch-root
module=/lib/modules/f2fs_mrr_userdata.ko
[ -f "$module" ] || module=/run/f2fs_mrr_userdata-r1.ko

log() { echo "MRR arch: $*"; }
fail() {
    echo "$*" > /run/arch-failure.txt
    log "$*"
    exit 1
}

# Convert a size such as 16GiB / 512MiB / 1234 into bytes.
# Accept any UUID when the config says auto; geometry already pins the
# partition, so this cannot pick up the wrong device.
uuid_match() {
    if [ "${MRR_USERDATA_UUID:-}" = auto ]; then
        return 0
    fi
    [ "$1" = "${MRR_USERDATA_UUID:-}" ]
}

to_bytes() {
    value=$1
    case $value in
        *KiB) echo $((${value%KiB} * 1024)) ;;
        *MiB) echo $((${value%MiB} * 1024 * 1024)) ;;
        *GiB) echo $((${value%GiB} * 1024 * 1024 * 1024)) ;;
        *KB)  echo $((${value%KB} * 1000)) ;;
        *MB)  echo $((${value%MB} * 1000 * 1000)) ;;
        *GB)  echo $((${value%GB} * 1000 * 1000 * 1000)) ;;
        *[!0-9]*) fail "unsupported size '$value' in $CONFIG" ;;
        *) echo "$value" ;;
    esac
}

# UFS enumeration is not stable across ABL boots, so identify userdata by
# geometry plus filesystem UUID instead of a hardcoded /dev/sdaNN name.
find_userdata() {
    entry= device_name= partname= uuid=
    for entry in /sys/class/block/*; do
        [ -f "$entry/partition" ] || continue
        [ "$(cat "$entry/start" 2>/dev/null || echo -1)" = "$MRR_USERDATA_START" ] || continue
        [ "$(cat "$entry/size" 2>/dev/null || echo -1)" = "$MRR_USERDATA_SECTORS" ] || continue
        device_name=/dev/$(basename "$entry")
        [ -b "$device_name" ] || continue
        partname=$(sed -n 's/^PARTNAME=//p' "$entry/uevent" 2>/dev/null || true)
        uuid=$(blkid "$device_name" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
        if [ "$partname" = userdata ] && uuid_match "$uuid"; then
            printf '%s\n' "$device_name"
            return 0
        fi
    done
    # Some Huawei kernels omit PARTNAME; geometry plus UUID is still unique.
    for entry in /sys/class/block/*; do
        [ -f "$entry/partition" ] || continue
        [ "$(cat "$entry/start" 2>/dev/null || echo -1)" = "$MRR_USERDATA_START" ] || continue
        [ "$(cat "$entry/size" 2>/dev/null || echo -1)" = "$MRR_USERDATA_SECTORS" ] || continue
        device_name=/dev/$(basename "$entry")
        [ -b "$device_name" ] || continue
        uuid=$(blkid "$device_name" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
        uuid_match "$uuid" || continue
        printf '%s\n' "$device_name"
        return 0
    done
    return 1
}

loop=
owned_outer=0
owned_root=0
cleanup() {
    result=$?
    if [ "$result" != 0 ] && [ "$owned_outer" = 1 ]; then
        if [ "$owned_root" = 1 ]; then umount "$root" || return; fi
        if [ -n "$loop" ]; then losetup -d "$loop" || return; fi
        # Keep tool evidence accessible to the diagnostic shell after unmount.
        if [ -f "$outer/mrr-linux/storage-state-v1/tool.log" ]; then
            cp "$outer/mrr-linux/storage-state-v1/tool.log" /run/mrr-storage/tool.log || true
        fi
        umount "$outer" || return
        rm -f /run/mrr-arch.loop
        [ -n "${device:-}" ] && blockdev --setro "$device" 2>/dev/null || true
    fi
}
trap cleanup EXIT

# --- pre-flight: refuse to start twice -----------------------------------
[ ! -e /run/mrr-arch.loop ] || fail 'arch root already mounted (/run/mrr-arch.loop exists)'
mountpoint -q "$root" && fail "$root is already a mount point"
mountpoint -q "$outer" && fail "$outer is already a mount point"

mkdir -p /run/mrr-storage "$outer" "$root"
chmod 0700 /run/mrr-storage

# --- userdata ------------------------------------------------------------
device="${MRR_USERDATA_DEVICE:-}"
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
[ "$(blockdev --getsize64 "$device")" = "$MRR_USERDATA_BYTES" ] ||
    fail "userdata size mismatch: $device"
uuid=$(blkid "$device" 2>/dev/null | sed -n 's/.*UUID="\([^"]*\)".*/\1/p')
uuid_match "$uuid" || fail "userdata UUID mismatch: $device ($uuid, expected $MRR_USERDATA_UUID)"
echo "$device" > /run/mrr-arch-device

# --- mount the F2FS container -------------------------------------------
# The validated writer module performs the fsync recovery this device needs.
if grep -q '^f2fs_mrr_userdata ' /proc/modules; then rmmod f2fs_mrr_userdata || true; fi
if grep -q '^f2fs_mrr_ro ' /proc/modules; then rmmod f2fs_mrr_ro || true; fi
insmod "$module" enable_userdata_write=1 || fail "cannot load $module"
blockdev --setrw "$device"
mount -t mrr_f2fs_userdata -o rw,noquota,nodiscard,background_gc=off "$device" "$outer" ||
    fail 'userdata read-write mount failed; refusing to fall back for Arch (a read-only root cannot run systemd)'
owned_outer=1

# Maintenance mode: stop after the F2FS container is mounted so the boot
# toggle can be flipped even when the Arch image itself is unusable.
if [ "${MRR_ARCH_USERDATA_ONLY:-0}" = 1 ]; then
    log "userdata mounted at $outer (maintenance mode; image untouched)"
    echo MRR_ARCH_USERDATA_MOUNTED
    exit 0
fi

image=$outer/$ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME
[ -d "$outer/$ARCH_IMAGE_DIR" ] || fail "$ARCH_IMAGE_DIR missing from userdata"
[ ! -L "$outer/$ARCH_IMAGE_DIR" ] || fail "$ARCH_IMAGE_DIR is a symlink"
[ -f "$image" ] || fail "$ARCH_IMAGE_NAME missing from userdata/$ARCH_IMAGE_DIR"
[ ! -L "$image" ] || fail "$ARCH_IMAGE_NAME is a symlink"

image_size=$(stat -c %s "$image")
min_bytes=$(to_bytes "$ARCH_IMAGE_MIN_SIZE")
max_bytes=$(to_bytes "$ARCH_IMAGE_MAX_SIZE")
[ "$image_size" -ge "$min_bytes" ] || fail "image too small: $image_size < $min_bytes bytes"
[ "$image_size" -le "$max_bytes" ] || fail "image too large: $image_size > $max_bytes bytes"

# The native controller validates the backing identity before any fsck writes.
# Exit 10 means an untouched queued request was deferred; normal boot is allowed.
set +e
/bin/mrr-storagectl apply > /run/mrr-storage/maintenance.log 2>&1
maintenance_rc=$?
set -e
case "$maintenance_rc" in
    0) log 'storage maintenance gate passed' ;;
    10) log 'storage request deferred; booting unchanged root' ;;
    *) fail "storage maintenance requires attention (rc=$maintenance_rc; see /run/mrr-storage/maintenance.log)" ;;
esac

# --- loop + ext4 --------------------------------------------------------
loop=$(losetup -f) || fail 'no free loop device'
losetup "$loop" "$image" || fail "losetup $loop $image failed"

if [ -n "$ARCH_FS_UUID" ]; then
    blkid "$loop" | grep -qF "UUID=\"$ARCH_FS_UUID\"" ||
        fail "ext4 UUID mismatch before repair: $loop"
fi

# The Arch root is a regular ext4 image inside Huawei userdata.  It must be
# checked while unmounted: repairing /dev/loop0 after switch_root would corrupt
# a live filesystem.  The static ARM64 e2fsck in the initramfs makes this an
# early boot gate. Exit 1 means repairs were made; reboot/error bits stop here.
fsck_log=/run/arch-root-fsck.log
set +e
/bin/e2fsck -pf "$loop" >"$fsck_log" 2>&1
fsck_rc=$?
set -e
case "$fsck_rc" in
    0|1) ;;
    *) fail "offline ext4 repair failed on $loop (e2fsck rc=$fsck_rc; see $fsck_log)" ;;
esac
set +e
/bin/e2fsck -fn "$loop" >>"$fsck_log" 2>&1
verify_rc=$?
set -e
[ "$verify_rc" = 0 ] ||
    fail "ext4 remains inconsistent after repair on $loop (verify rc=$verify_rc; see $fsck_log)"
sync
log "offline ext4 check passed (repair rc=$fsck_rc)"

if [ -n "$ARCH_FS_UUID" ]; then
    blkid "$loop" | grep -qF "UUID=\"$ARCH_FS_UUID\"" ||
        fail "ext4 UUID mismatch on $loop (expected $ARCH_FS_UUID): $(blkid "$loop" 2>/dev/null || echo unreadable)"
fi
mount -t ext4 -o rw,nodiscard "$loop" "$root" ||
    fail "ext4 mount failed on $loop; run e2fsck on the image before retrying"
owned_root=1

# The marker file carries provenance lines after the first one (stage, build
# time, base tarball hash), so compare only the first line.  verify-arch-image
# already did this; the runtime check did not, and a base image built with the
# full marker could never mount.
marker=$(head -1 "$root/etc/mrr-arch-image" 2>/dev/null || true)
[ "$marker" = "$ARCH_IMAGE_MARKER" ] ||
    fail "arch image marker invalid: '$marker' != '$ARCH_IMAGE_MARKER'"

echo "$loop" > /run/mrr-arch.loop
echo "$loop" > /run/mrr-storage/root-loop
echo "$device" > /run/mrr-storage/outer-device
log "mounted $image on $loop at $root"
echo MRR_ARCH_IMAGE_MOUNTED
