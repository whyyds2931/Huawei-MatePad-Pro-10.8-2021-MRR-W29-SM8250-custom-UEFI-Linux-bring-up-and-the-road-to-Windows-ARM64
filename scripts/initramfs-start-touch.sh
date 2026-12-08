#!/bin/sh
# Bounded startup: creating an I2C device does not prove its probe succeeded.
# Preserve USB diagnostics even if the touch controller never becomes ready.
set -eu
bus=/sys/bus/i2c/devices/i2c-13
device=/sys/bus/i2c/devices/13-005d
driver=/sys/bus/i2c/drivers/mrr_gt7382
i=0
while [ ! -w "$bus/new_device" ] && [ "$i" -lt 10 ]; do
  sleep 1
  i=$((i + 1))
done
[ -w "$bus/new_device" ] || { echo 'Touch bus 13 unavailable'; exit 1; }
if [ ! -d "$driver" ]; then
  insmod /lib/modules/mrr_gt7382.ko
fi
if [ ! -d "$device" ]; then
  echo mrr_gt7382 0x5d > "$bus/new_device"
fi
i=0
while [ ! -L "$device/driver" ] && [ "$i" -lt 5 ]; do
  sleep 1
  echo 13-005d > "$driver/bind" || true
  i=$((i + 1))
done
[ -L "$device/driver" ] &&
  [ "$(basename "$(readlink -f "$device/driver")")" = mrr_gt7382 ] || {
  echo 'GT7382 binding failed; USB shell remains available'; exit 1;
}
echo 'GT7382 binding confirmed'
