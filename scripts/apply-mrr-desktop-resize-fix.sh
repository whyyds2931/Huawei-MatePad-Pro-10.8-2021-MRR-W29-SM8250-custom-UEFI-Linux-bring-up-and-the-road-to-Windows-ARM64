#!/bin/bash
# Apply the 2026-12-05 measured Qt Widgets resize fix without restarting Plasma.
set -euo pipefail
desktop_user=${MRR_DESKTOP_USER:-mrr}
if [ "$(id -u)" -eq 0 ]; then
    desktop_uid=$(id -u "$desktop_user")
    exec runuser -u "$desktop_user" -- env \
        XDG_RUNTIME_DIR="/run/user/$desktop_uid" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$desktop_uid/bus" \
        bash "$0" "$@"
fi
config_dir=${XDG_CONFIG_HOME:-$HOME/.config}
state_dir=${XDG_STATE_HOME:-$HOME/.local/state}/mrr-desktop-resize
mkdir -p "$state_dir"
previous=$(kreadconfig6 --file kdeglobals --group KDE --key widgetStyle --default Breeze)
if [ "$previous" != Breeze ]; then
    backup_dir=$(mktemp -d "$state_dir/backup-XXXXXXXX")
    cp -p "$config_dir/kdeglobals" "$backup_dir/kdeglobals"
    printf 'Saved original settings: %s/kdeglobals\n' "$backup_dir"
    kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle Breeze
fi
# KDE's StyleChanged notification lets existing Qt Widgets apps reload their style.
dbus-send --session --type=signal /KGlobalSettings \
    org.kde.KGlobalSettings.notifyChange int32:2 int32:0
printf 'Application widget style: '
kreadconfig6 --file kdeglobals --group KDE --key widgetStyle
