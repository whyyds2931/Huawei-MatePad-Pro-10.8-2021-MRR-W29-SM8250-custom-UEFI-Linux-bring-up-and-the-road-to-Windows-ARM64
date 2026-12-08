#!/bin/sh
# On-device rootfs install, after booting the matching sleepfix1 recovery.
# Payload directory must contain the three files named below.
set -eu
payload=${1:?Pass payload directory}
desktop_user=${2:-mrr}
test "$(id -u)" = 0
desktop_uid=$(id -u "$desktop_user")
user_home=$(getent passwd "$desktop_user" | cut -d: -f6)
u() { runuser -u "$desktop_user" -- env XDG_RUNTIME_DIR="/run/user/$desktop_uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$desktop_uid/bus" "$@"; }
for file in mrr_rt8555.ko mrr-display-backlight.py mrr-display-backlight.service; do
    test -s "$payload/$file"
done
test "$(modinfo -F vermagic "$payload/mrr_rt8555.ko" | cut -d' ' -f1)" = "$(uname -r)"
mkdir -p /var/lib/mrr-baselines
backup=$(mktemp -d /var/lib/mrr-baselines/display-sleepfix.XXXXXX)
for file in "$user_home/.config/powerdevilrc" "$user_home/.config/kscreenlockerrc" "$user_home/.config/autostart/mrr-backlight-bridge.desktop" /usr/lib/mrr-modules/peripherals/mrr_rt8555.ko; do
    test ! -f "$file" || cp -p "$file" "$backup/"
done
u systemctl --user stop 'app-mrr\x2dbacklight\x2dbridge@autostart.service' || true
# The legacy .desktop may be root-owned, so set Hidden as root.
if test -f "$user_home/.config/autostart/mrr-backlight-bridge.desktop"; then
    kwriteconfig6 --file "$user_home/.config/autostart/mrr-backlight-bridge.desktop" --group 'Desktop Entry' --key Hidden true
    grep -q '^Hidden=true$' "$user_home/.config/autostart/mrr-backlight-bridge.desktop"
fi
install -m 644 "$payload/mrr_rt8555.ko" /usr/lib/mrr-modules/peripherals/mrr_rt8555.ko
install -m 755 "$payload/mrr-display-backlight.py" /usr/local/bin/mrr-display-backlight.py
install -m 644 "$payload/mrr-display-backlight.service" /etc/systemd/system/mrr-display-backlight.service
for profile in AC Battery LowBattery; do
    u kwriteconfig6 --file powerdevilrc --group "$profile" --group SuspendAndShutdown --key PowerButtonAction 128
    u kwriteconfig6 --file powerdevilrc --group "$profile" --group Display --key TurnOffDisplayWhenIdle true
    u kwriteconfig6 --file powerdevilrc --group "$profile" --group Display --key TurnOffDisplayIdleTimeoutSec 120
    u kwriteconfig6 --file powerdevilrc --group "$profile" --group Display --key LockBeforeTurnOffDisplay true
done
u kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock true
u kwriteconfig6 --file kscreenlockerrc --group Daemon --key Timeout 2
u kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume true
u systemctl --user daemon-reload
systemctl daemon-reload
systemctl enable --now mrr-display-backlight.service
u systemctl --user restart plasma-powerdevil.service
u busctl --user call org.freedesktop.ScreenSaver /ScreenSaver org.kde.screensaver configure
echo "Installed display policy. Backup: $backup"
