#!/bin/sh
# Optional display-side workaround, separate from Firefox renderer preferences.
# Usage on tablet: script.sh enable PATH_TO_EFFECT_PACKAGE | script.sh disable
set -eu
action=${1:?enable or disable}
uid=$(id -u mrr)
as_user() {
    runuser -u mrr -- env XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" "$@"
}
case "$action" in
enable)
    source=${2:?Path to mrr-smooth-resize package}
    test -f "$source/metadata.json"
    test -f "$source/contents/code/main.js"
    destination=/home/mrr/.local/share/kwin/effects/mrr-smooth-resize
    install -d -o mrr -g mrr "$destination/contents/code"
    install -m 644 -o mrr -g mrr "$source/metadata.json" "$destination/metadata.json"
    install -m 644 -o mrr -g mrr "$source/contents/code/main.js" "$destination/contents/code/main.js"
    as_user qdbus6 org.kde.KWin /Effects unloadEffect mrr-smooth-resize || true
    result=$(as_user qdbus6 org.kde.KWin /Effects loadEffect mrr-smooth-resize)
    test "$result" = true
    as_user kwriteconfig6 --file kwinrc --group Plugins --key mrr-smooth-resizeEnabled true
    ;;
disable)
    as_user kwriteconfig6 --file kwinrc --group Plugins --key mrr-smooth-resizeEnabled --delete
    as_user qdbus6 org.kde.KWin /Effects unloadEffect mrr-smooth-resize
    ;;
*) echo 'Expected enable or disable' >&2; exit 2 ;;
esac
