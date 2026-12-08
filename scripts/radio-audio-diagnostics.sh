#!/bin/sh
# Read-only inventory; do not pair, connect, play audio or modify partitions.
echo 'MRR radio/audio diagnostic'
uname -a
cat /proc/cmdline
echo '--- network ---'
ls -l /sys/class/net
ls -l /sys/class/ieee80211 2>/dev/null
echo '--- PCI ---'
for dev in /sys/bus/pci/devices/*; do
    [ -d "$dev" ] || continue
    echo "$dev"
    cat "$dev/vendor" "$dev/device"
    readlink "$dev/driver"
done
echo '--- Bluetooth ---'
ls -l /sys/class/bluetooth 2>/dev/null
echo '--- remoteproc ---'
for dev in /sys/class/remoteproc/*; do
    [ -d "$dev" ] || continue
    echo "$dev"
    cat "$dev/name" "$dev/firmware" "$dev/state"
done
echo '--- audio ---'
cat /proc/asound/cards 2>/dev/null
ls /sys/bus/aprbus/devices /sys/bus/rpmsg/devices 2>/dev/null
echo '--- deferred ---'
cat /sys/kernel/debug/devices_deferred
echo '--- subsystem messages ---'
dmesg | grep -iE 'ath11k|wlan|qca|bluetooth|hci|pcie|mhi|remoteproc|adsp|q6|apr|pdr|firmware|fatal' | tail -160
echo '--- mounts ---'
cat /proc/mounts
