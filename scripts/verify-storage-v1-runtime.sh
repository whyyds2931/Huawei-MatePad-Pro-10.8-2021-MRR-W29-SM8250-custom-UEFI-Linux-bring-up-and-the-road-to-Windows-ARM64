#!/bin/bash
# Read-only final acceptance of this installation, after both OS round trips.
set -euo pipefail
test "$(uname -r)" = 7.2.0-g9814fb2a88ea-dirty
test "$(systemctl is-system-running)" = running
test -z "$(systemctl --failed --no-legend)"
pgrep -x kwin_wayland
pgrep -x plasmashell
mountpoint -q /run/mrr-storage/userdata
mountpoint -q /run/initramfs/userdata-anchor
test -x /run/initramfs/shutdown
sha256sum -c /var/lib/mrr-storage/pre-growth.sha256
test "$(cat /var/lib/mrr-storage/roundtrip2.txt)" = MRR_STORAGE_LINUX_ROUNDTRIP2_20261206
mrr-storagectl status | python3 -c '
import json,sys
s=json.load(sys.stdin)
assert s["root_matches"]
assert s["phase"]=="COMMITTED" and s["sequence"]==9
assert s["length"]==s["ext4_bytes"]==s["target"]==21474836480
print(json.dumps(s))'
for unit in mrr-touch mrr-radio-audio mrr-peripherals mrr-sensors mrr-display-backlight mrr-audio-route mrr-microphone-route mrr-usb9-phy mrr-otg10 mrr-rt8979-detector mrr-usb-serial-role; do
    systemctl is-active "$unit"
done
test "$(cat /sys/class/udc/*/state)" = configured
sha256sum /dev/disk/by-partlabel/recovery
cat /proc/sys/kernel/random/boot_id
df -h / /run/mrr-storage/userdata
echo MRR_STORAGE_ROUNDTRIPS_RUNTIME_PASS
