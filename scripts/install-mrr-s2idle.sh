#!/bin/sh
# Enable manual s2idle on the tested sleepfix1 baseline; never auto-suspend.
set -eu
config=${1:?Pass config/systemd/90-mrr-s2idle.conf}
test "$(id -u)" = 0
test "$(cat /sys/power/mem_sleep)" = '[s2idle]'
systemctl is-active --quiet mrr-display-backlight.service
test -s "$config"
mkdir -p /var/lib/mrr-baselines /etc/systemd/sleep.conf.d
backup=$(mktemp -d /var/lib/mrr-baselines/pre-s2idle.XXXXXX)
cp -p /home/mrr/.config/powerdevilrc "$backup/"
for unit in sleep.target suspend.target; do
    if test -L "/etc/systemd/system/$unit"; then
        cp -P "/etc/systemd/system/$unit" "$backup/$unit"
    fi
done
target=/etc/systemd/sleep.conf.d/90-mrr-s2idle.conf
test ! -f "$target" || cp -p "$target" "$backup/"
u() { runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/$(id -u mrr) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u mrr)/bus "$@"; }
for profile in AC Battery LowBattery; do
    u kwriteconfig6 --file powerdevilrc --group "$profile" --group SuspendAndShutdown --key AutoSuspendAction 0
done
install -m 644 "$config" "$target"
systemctl unmask sleep.target suspend.target
systemctl daemon-reload
u systemctl --user restart plasma-powerdevil.service
busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanSuspend
echo "Manual s2idle enabled. Backup: $backup"
