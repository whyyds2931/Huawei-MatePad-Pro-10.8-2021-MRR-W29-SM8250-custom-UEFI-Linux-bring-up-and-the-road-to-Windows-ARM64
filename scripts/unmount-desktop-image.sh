#!/bin/sh
# Run only after stopping the desktop session, from outside its chroot.
set -eu
for entry in /proc/[0-9]*; do
    test "$(readlink "$entry/root" 2>/dev/null || true)" != /run/mrr-desktop-image
done
loop=$(cat /run/mrr-desktop.loop)
case "$loop" in /dev/loop[0-9]*) ;; *) exit 2 ;; esac
test "$(cat /sys/class/block/${loop##*/}/loop/backing_file)" = /run/android-data-rw/mrr-linux/desktop.img
sync
umount /run/mrr-desktop-image
if mountpoint -q /run/mrr-desktop-lower; then umount /run/mrr-desktop-lower; fi
if mountpoint -q /run/mrr-desktop-tmp; then umount /run/mrr-desktop-tmp; fi
losetup -d "$loop"
sync
if mountpoint -q /run/android-data-rw; then umount /run/android-data-rw; fi
blockdev --setro /dev/sda41
rm /run/mrr-desktop.loop
rm -f /run/mrr-userdata-mode
echo MRR_DESKTOP_IMAGE_CLEANLY_UNMOUNTED
