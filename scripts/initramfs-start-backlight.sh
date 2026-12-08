#!/bin/sh
# Wait for the dynamically enabled GENI adapters before probing the pair.
set -eu
[ ! -d /sys/class/backlight/mrr_rt8555_diag ] || exit 0
if ! grep -q '^mrr_backlight_bus ' /proc/modules; then
    insmod /lib/modules/mrr_backlight_bus.ko
fi
attempt=0
while [ "$attempt" -lt 30 ]; do
    if [ -d /sys/bus/i2c/devices/i2c-11 ] && [ -d /sys/bus/i2c/devices/i2c-2 ]; then
        if insmod /lib/modules/mrr_rt8555.ko; then
            test -d /sys/class/backlight/mrr_rt8555_diag
            echo 'MRR paired backlight ready'
            exit 0
        fi
    fi
    attempt=$((attempt+1))
    sleep 1
done
echo 'Backlight probe timed out; firmware brightness remains in use' >&2
exit 1
