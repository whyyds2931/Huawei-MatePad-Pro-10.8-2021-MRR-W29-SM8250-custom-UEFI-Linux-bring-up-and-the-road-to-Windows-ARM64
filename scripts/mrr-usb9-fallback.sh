#!/bin/sh
set -eu
base=/var/lib/mrr-usb9
test -e /proc/device-tree/chosen/mrr,usb9-phy || exit 0
test -e "$base/armed" || exit 0
mv "$base/armed" "$base/consumed"
sleep 110
udc_ok=0
dsi_ok=0
plasma_ok=0
grep -q configured /sys/class/udc/*/state 2>/dev/null && udc_ok=1
grep -q connected /sys/class/drm/card*-DSI-1/status 2>/dev/null && dsi_ok=1
if pgrep -u mrr -x kwin_wayland >/dev/null 2>&1 &&
   pgrep -u mrr -x plasmashell >/dev/null 2>&1; then
    plasma_ok=1
fi
printf 'udc=%s dsi=%s plasma=%s\n' "$udc_ok" "$dsi_ok" "$plasma_ok" \
    > "$base/last-check.txt"
if [ "$udc_ok" -ne 1 ] || [ "$dsi_ok" -ne 1 ] || [ "$plasma_ok" -ne 1 ]; then
    dmesg > "$base/failure-dmesg.txt"
    cat /sys/kernel/debug/devices_deferred > "$base/failure-deferred.txt"
    find /sys/class/drm -maxdepth 2 -type f -name status -print -exec cat {} \; \
        > "$base/failure-drm.txt" 2>&1 || true
    sync
    systemctl reboot --reboot-argument=bootloader
fi
