#!/bin/sh
echo 'Retired patch desktop prototype; no partitions will be mounted.' >&2
exit 1
# Read the verified desktop segments and mount ONLY the bounded test home.
set -eu
set -o pipefail
. /etc/mrr-desktop-layout
root=/run/mrr-desktop
archive=/run/mrr-desktop.tar.xz
esp=/run/mrr-desktop-esp
locked=0
loopdev=
cleanup() {
    if mountpoint -q "$esp"; then umount "$esp" || return 1; fi
    [ -z "$loopdev" ] || losetup -d "$loopdev"
    [ "$locked" -eq 0 ] || rmdir /run/mrr-esp-lock
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
selected=
for attempt in $(seq 1 40); do
    selected=$(/bin/mrr-save-diag --find-patch) && break
    sleep 1
done
[ -b "$selected" ]
for attempt in $(seq 1 40); do
    if mkdir /run/mrr-esp-lock 2>/dev/null; then locked=1; break; fi
    sleep 1
done
[ "$locked" -eq 1 ]
mkdir -p "$esp"
loopdev=$(/bin/mrr-diag-loop "$selected")
mount -t vfat -o ro,nodev,nosuid,noexec "$loopdev" "$esp"
[ "$(stat -c %s "$esp/linux/rootfs.head")" = "$HEAD_BYTES" ]
cp "$esp/linux/rootfs.head" "$archive"
cleanup
locked=0
loopdev=
# These bounds are also enforced by the offline packer and integration tests.
[ "$GAP_OFFSET" = 193986560 ] && [ "$GAP_BYTES" = 6291456 ]
[ "$TAIL_OFFSET" = 219152384 ] && [ "$TAIL_BYTES" -le 49283072 ]
[ "$ROOTFS_BYTES" -eq $((HEAD_BYTES + GAP_BYTES + TAIL_BYTES)) ]
dd if="$selected" bs=4096 skip=$((GAP_OFFSET/4096)) count=$((GAP_BYTES/4096)) 2>/dev/null >> "$archive"
dd if="$selected" bs=4096 skip=$((TAIL_OFFSET/4096)) count=$(((TAIL_BYTES+4095)/4096)) 2>/dev/null >> "$archive"
truncate -s "$ROOTFS_BYTES" "$archive"
[ "$(sha256sum "$archive" | cut -d ' ' -f 1)" = "$ROOTFS_SHA256" ]
echo 'Desktop archive SHA256 verified'
[ ! -e "$root" ]
mkdir "$root"
xz -dc "$archive" | tar -xf - -C "$root"
rm "$archive"
mkdir -p /run/mrr-home
homeloop=$(/bin/mrr-diag-loop --home "$selected")
if ! mount -t ext4 -o nodev,nosuid,noatime "$homeloop" /run/mrr-home; then
    losetup -d "$homeloop"
    exit 1
fi
echo "$homeloop" > /run/mrr-home-loop
if [ ! -f /run/mrr-home/.mrr-home-v1 ]; then
    [ ! -e /run/mrr-home/mrr ] || { echo 'Incomplete home initialization; refusing overwrite'; exit 1; }
    cp -a "$root/home/mrr" /run/mrr-home/
    printf '%s\n' "$HOME_UUID" > /run/mrr-home/.mrr-home-v1
    sync
fi
[ "$(cat /run/mrr-home/.mrr-home-v1)" = "$HOME_UUID" ]
mount --bind /run/mrr-home "$root/home"
ln -sf /usr/share/zoneinfo/Asia/Shanghai "$root/etc/localtime"
if [ -f /lib/modules/mrr_backlight_bus.ko ]; then
    insmod /lib/modules/mrr_backlight_bus.ko
    insmod /lib/modules/mrr_rt8555.ko
fi
for attempt in $(seq 1 30); do
    [ -L /sys/bus/i2c/devices/13-005d/driver ] && break
    sleep 1
done
/bin/mrr-start-desktop-ram
echo 'Desktop running with a bounded 24 MiB persistent home on test patch'
