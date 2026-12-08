#!/bin/bash
# Install desktop controls only after the matching initramfs preserves userdata.
set -euo pipefail
test "$(id -u)" = 0
cd "$(dirname "$0")"
sha256sum -c SHA256SUMS
test -x /run/initramfs/shutdown
test -f /run/initramfs/etc/mrr-storage-loop
./mrr-storagectl status | python3 -c 'import json,sys; assert json.load(sys.stdin)["root_matches"]'
install -Dm755 mrr-storagectl /usr/local/sbin/mrr-storagectl
install -Dm755 mrr-storage-monitor.py /usr/local/libexec/mrr-storage-monitor
install -Dm755 mrr-switch-system.sh /usr/local/sbin/mrr-switch-system
install -Dm755 mrr-set-boot-target.py /usr/local/libexec/mrr-set-boot-target
install -Dm644 mrr-storage-monitor.service /etc/systemd/system/mrr-storage-monitor.service
install -Dm644 mrr-storage-monitor.timer /etc/systemd/system/mrr-storage-monitor.timer
if [ ! -e /etc/mrr-storage-mode ]; then printf 'notify\n' >/etc/mrr-storage-mode; fi
systemctl daemon-reload
systemctl enable --now mrr-storage-monitor.timer
systemctl start mrr-storage-monitor.service
echo MRR_STORAGE_DESKTOP_INSTALLED
