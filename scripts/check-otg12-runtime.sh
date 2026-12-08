#!/bin/bash
# Read-only check. Never unbind active-source Type-C on the mic4 kernel.
set -eu
cat /proc/sys/kernel/random/boot_id
uname -r
systemctl --failed --no-pager
systemctl is-active display-manager mrr-charger mrr-otg10 mrr-usb-serial-role
cat /sys/class/typec/port0/power_role /sys/class/typec/port0/data_role
cat /sys/class/usb_role/*/role
lsusb
lsusb -t
grep -E 'gpio(91 |100 |114 |162 )' /sys/kernel/debug/gpio
journalctl -b -u mrr-usb-serial-role --no-pager -n 12
dmesg | grep -E 'OTG |usb [0-9]|xhci|hid-generic|I/O error|Oops' | tail -40
