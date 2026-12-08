#!/bin/sh
set -eu

module=/usr/lib/modules/$(uname -r)/kernel/drivers/input/touchscreen/mrr_gt7382.ko
bus=/sys/bus/i2c/devices/i2c-13
device=/sys/bus/i2c/devices/13-005d

[ -e "$device/driver" ] && exit 0
[ -e "$module" ] || exit 1
grep -q '^mrr_gt7382 ' /proc/modules || /usr/bin/insmod "$module"
[ -e "$device" ] || printf 'mrr_gt7382 0x5d\n' > "$bus/new_device"
for i in $(seq 1 20); do
    [ -e "$device/driver" ] && exit 0
    sleep 1
done
exit 1
