#!/bin/sh
set -eu
base=/var/lib/mrr-otg10
test -e /proc/device-tree/chosen/mrr,otg10 || exit 0
if test -e "$base/armed"; then
    mv "$base/armed" "$base/consumed"
    (
        sleep 100
        if ! grep -q configured /sys/class/udc/*/state 2>/dev/null ||
           ! systemctl is-active --quiet display-manager; then
            dmesg > "$base/failure-dmesg.txt"
            cat /sys/kernel/debug/devices_deferred > "$base/failure-deferred.txt"
            sync
            systemctl reboot --reboot-argument=bootloader
        fi
    ) &
fi
insmod "$base/mrr-otg-vbus.ko"
wait
