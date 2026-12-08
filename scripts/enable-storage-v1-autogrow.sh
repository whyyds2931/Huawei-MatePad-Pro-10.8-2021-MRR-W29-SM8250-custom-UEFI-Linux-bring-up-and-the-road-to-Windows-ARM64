#!/bin/bash
# Run only after successful real dual-OS acceptance; never reboots or grows now.
set -euo pipefail
test "$(id -u)" = 0
test "$(cat /var/lib/mrr-storage/roundtrip2.txt)" = MRR_STORAGE_LINUX_ROUNDTRIP2_20261206
test "$(cat /etc/mrr-storage-mode)" = notify
mrr-storagectl status | python3 -c '
import json,sys
s=json.load(sys.stdin)
assert s["root_matches"] and s["phase"]=="COMMITTED" and s["sequence"]==9
assert s["length"]==s["ext4_bytes"]==21474836480
assert s["root_used_percent"]<85 and s["root_available"]>=2*1024**3'
cp -p /etc/mrr-storage-mode /var/lib/mrr-storage/mode-before-autogrow
printf 'next-boot\n' >/etc/mrr-storage-mode.new
chmod 644 /etc/mrr-storage-mode.new
mv /etc/mrr-storage-mode.new /etc/mrr-storage-mode
systemctl enable --now mrr-storage-monitor.timer
systemctl start mrr-storage-monitor.service
test "$(systemctl show -p Result --value mrr-storage-monitor.service)" = success
test "$(systemctl is-active mrr-storage-monitor.timer)" = active
systemctl start mrr-storage-monitor.service
mrr-storagectl status
cat /etc/mrr-storage-mode /run/mrr-storage/monitor.json
echo MRR_STORAGE_AUTOGROW_ENABLED_NO_PENDING_REQUEST
