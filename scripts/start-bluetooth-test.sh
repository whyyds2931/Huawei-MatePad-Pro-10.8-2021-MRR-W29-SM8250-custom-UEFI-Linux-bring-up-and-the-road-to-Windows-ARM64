#!/bin/sh
# Run in the initramfs hosting a prepared desktop. No persistent storage writes.
# The controller requires its factory address; an explicitly supplied temporary
# address is accepted for this RAM-only test environment, never as a default.
set -eu
root=${MRR_DESKTOP_ROOT:-/run/mrr-desktop}
case "$root" in /run/mrr-desktop|/run/mrr-desktop-image) ;; *) exit 2 ;; esac
chroot_run() { /bin/busybox chroot "$root" "$@"; }
test -S "$root/run/dbus/system_bus_socket"
test -x "$root/usr/lib/bluetooth/bluetoothd"
# rfkill is a misc device, not in a subsystem named rfkill. Apply the
# installed default udev permissions so the Blueman applet can read it.
chroot_run /bin/udevadm trigger --subsystem-match=misc --sysname-match=rfkill --action=add
chroot_run /bin/udevadm settle --timeout=5
chroot_run /bin/su -s /bin/sh mrr -c 'test -r /dev/rfkill'
chroot_run /usr/bin/btmgmt -i 0 config > /run/mrr-bt-config.txt
if grep -q 'missing options:.*public-address' /run/mrr-bt-config.txt; then
    test -n "${MRR_BT_TEST_ADDRESS:-}" || {
        echo 'Bluetooth needs its factory address, or an explicitly chosen test address.' >&2
        exit 2
    }
    chroot_run /usr/bin/btmgmt -i 0 public-addr "$MRR_BT_TEST_ADDRESS"
    ready=0
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        chroot_run /usr/bin/btmgmt -i 0 info > /run/mrr-bt-info.txt
        if grep -q 'Primary controller' /run/mrr-bt-info.txt; then ready=1; break; fi
        sleep 1
    done
    test "$ready" = 1
fi
chroot_run /usr/bin/btmgmt -i 0 power on
chroot_run /usr/bin/btmgmt -i 0 le on
chroot_run /usr/bin/btmgmt -i 0 ssp on
if ! pidof bluetoothd >/dev/null; then
    setsid /bin/busybox chroot "$root" /usr/lib/bluetooth/bluetoothd --nodetach \
        > /run/mrr-bluetoothd.log 2>&1 < /dev/null &
fi
echo 'Bluetooth service started; verify the adapter before opening the manager.'
