#!/bin/bash
# Controller-only test while connected to PC: never enable the VBUS regulator.
set -eu
exec >/var/lib/mrr-otg10/host-test.txt 2>&1
role=(/sys/class/usb_role/*/role)
test "${#role[@]}" -eq 1
test "$(cat "${role[0]}")" = device
trap 'echo device >"${role[0]}"' EXIT
echo "BOOT $(cat /proc/sys/kernel/random/boot_id)"
echo host >"${role[0]}"
sleep 3
echo "ROLE $(cat "${role[0]}")"
lsusb -t
ls -l /sys/bus/platform/drivers/xhci-hcd/
grep -E 'gpio(91|100|114|162) ' /sys/kernel/debug/gpio
echo device >"${role[0]}"
sleep 5
cat /sys/class/udc/*/state
echo END
