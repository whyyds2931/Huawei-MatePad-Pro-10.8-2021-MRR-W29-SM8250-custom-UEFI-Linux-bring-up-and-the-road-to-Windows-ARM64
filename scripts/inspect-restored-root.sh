#!/bin/bash
# Read-only audit of the device-exported root image; never touches the tablet.
set -euo pipefail
image=/mnt/e/mrr-w29-backup/restore-latest-20261205/arch-root-restored.img
show() {
    echo "PATH: $1"
    /usr/sbin/debugfs -R "${2:-stat} $1" "$image" 2>/dev/null
}
show /etc/mrr-arch-image cat
show /etc/systemd/system/default.target
show /etc/systemd/system/sddm.service
show /etc/systemd/system/getty@tty1.service.d/autologin.conf cat
show /home/mrr/.bash_profile cat
show /usr/local/bin/mrr-start-plasma cat
show /etc/systemd/system/multi-user.target.wants 'ls -l'
show /etc/NetworkManager/system-connections 'ls -l'
show /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29 'ls -l'
show /etc/systemd/logind.conf.d 'ls -l'
show /var/lib/mrr/weston-gate-ok cat
show /etc/modprobe.d 'ls -l'
