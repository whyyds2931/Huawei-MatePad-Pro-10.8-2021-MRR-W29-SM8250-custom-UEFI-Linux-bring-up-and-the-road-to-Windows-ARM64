#!/bin/sh
# Read-only OTG/Type-C evidence collector.  Run as root while an accessory is
# inserted; it never changes the USB role or enables VBUS.
set -u
out=${1:-/var/log/mrr-otg-live.log}
mkdir -p "$(dirname "$out")"
exec >"$out" 2>&1
echo "OTG_DIAG_START $(date -Ins)"
echo "BOOT_ID $(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
for i in $(seq 1 30); do
  echo "--- SAMPLE $i $(date -Ins) ---"
  echo "ROLE $(cat /sys/class/usb_role/*/role 2>/dev/null || true)"
  for f in /sys/class/typec/port0/{power_role,data_role,port_type,orientation}; do
    [ -r "$f" ] && printf '%s=' "$f" && cat "$f"
  done
  for f in /sys/class/udc/*/state; do [ -r "$f" ] && printf '%s=' "$f" && cat "$f"; done
  echo "USB_DEVICES"
  ls -1 /sys/bus/usb/devices 2>/dev/null | tr '\n' ' '; echo
  command -v lsusb >/dev/null 2>&1 && lsusb || true
  echo "GPIO"
  grep -E 'gpio(91|100|114|162) ' /sys/kernel/debug/gpio 2>/dev/null || true
  echo "VBUS_REG"
  for f in /sys/class/regulator/*/name; do
    [ "$(cat "$f" 2>/dev/null)" = mrr-otg-vbus ] || continue
    d=${f%/name}; for x in state microvolts; do [ -r "$d/$x" ] && printf '%s=' "$x" && cat "$d/$x"; done
  done
  echo "DMESG"
  dmesg | tail -12
  sleep 1
done
echo "OTG_DIAG_END $(date -Ins)"
