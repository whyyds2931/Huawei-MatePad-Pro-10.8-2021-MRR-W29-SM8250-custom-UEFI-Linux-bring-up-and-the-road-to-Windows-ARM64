#!/bin/sh
set -eu
fail() {
    echo "$1" > /run/desktop-start-failure.txt
    echo "MRR desktop: $1" > /dev/console 2>/dev/null || true
    exit 1
}
/bin/mrr-mount-desktop || fail "desktop storage setup failed; see /run/desktop-start.log"
/bin/mrr-desktop-time restore || echo 'RTC calibration unavailable; desktop time needs synchronization'
cleanup() {
    result=$?
    if [ "$result" != 0 ]; then
        /bin/mrr-stop-desktop /run/mrr-desktop-image && /bin/mrr-unmount-desktop
    fi
}
trap cleanup EXIT
count=0
while :; do
    found=0
    for event in /sys/class/input/event*; do
        [ "$(cat "$event/device/name" 2>/dev/null)" != 'MRR-W29 GT7382 diagnostic touch' ] || found=1
    done
    [ "$found" = 0 ] || break
    count=$((count+1))
    if [ "$count" -ge 60 ]; then
        # Touch is optional for bringing up the graphical session.  A failed
        # GT7382 probe must leave the desktop and serial shell usable so the
        # failure can be diagnosed from the running system.
        echo 'MRR desktop: touch device not ready; starting without touch' > /dev/console 2>/dev/null || true
        break
    fi
    sleep 1
done
MRR_DESKTOP_ROOT=/run/mrr-desktop-image MRR_DESKTOP_STORAGE=image \
MRR_DESKTOP_RENDERER=gpu-full \
MRR_GPU_SHIM=/lib/mrr-simpledrm-atomic.so \
MRR_GPU_DRI=/lib/mrr-gpu-userspace/usr/lib/dri \
/bin/mrr-start-desktop
/bin/mrr-desktop-control > /run/mrr-desktop-control.log 2>&1 &
