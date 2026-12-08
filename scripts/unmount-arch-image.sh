#!/bin/sh
# Tear down the Arch root: ext4 mount, loop device and the F2FS container.
# Safe to run repeatedly; used on failed switches and by the boot toggle.
set -eu

CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
ARCH_IMAGE_DIR=mrr-linux
if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

root=/run/mrr-arch-root
alt=/archroot
outer=/run/mrr-storage/userdata
device_file=/run/mrr-arch-device

log() { echo "MRR arch unmount: $*"; }
status=0

for m in "$root" "$alt"; do
    if mountpoint -q "$m"; then
        umount "$m" || { log "busy: $m"; status=1; }
    fi
done
[ "$status" = 0 ] || exit "$status"

if [ -e /run/mrr-arch.loop ]; then
    loop=$(cat /run/mrr-arch.loop)
    if [ -n "$loop" ]; then
        losetup -d "$loop" 2>/dev/null || { log "cannot detach $loop"; exit 1; }
    fi
    rm -f /run/mrr-arch.loop
fi

if [ "$status" = 0 ]; then
    if mountpoint -q "$outer"; then
        umount "$outer" || { log "busy: $outer"; status=1; }
    fi
    if [ -f "$device_file" ]; then
        # Leave userdata read-only so an accidental second mount cannot
        # write to F2FS from two code paths.
        blockdev --setro "$(cat "$device_file")" 2>/dev/null || true
        rm -f "$device_file"
    fi
fi

[ "$status" = 0 ] && log 'clean'
exit "$status"
