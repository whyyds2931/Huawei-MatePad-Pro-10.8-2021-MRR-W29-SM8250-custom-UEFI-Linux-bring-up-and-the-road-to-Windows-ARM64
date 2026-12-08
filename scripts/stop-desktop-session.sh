#!/bin/sh
# Stop only processes whose chroot is the selected MatePad desktop root.
set -eu
root=$1
case "$root" in /run/mrr-desktop|/run/mrr-desktop-image) ;; *) exit 2 ;; esac
targets() {
    for entry in /proc/[0-9]*; do
        [ "$(readlink "$entry/root" 2>/dev/null || true)" != "$root" ] || echo "${entry##*/}"
    done
}
for pid in $(targets); do kill -TERM "$pid" 2>/dev/null || true; done
count=0
while [ -n "$(targets)" ] && [ "$count" -lt 10 ]; do sleep 1; count=$((count+1)); done
for pid in $(targets); do kill -KILL "$pid" 2>/dev/null || true; done
sleep 1
test -z "$(targets)"
sync
for relative in usr/local/lib/libmrr-simpledrm-atomic.so run/mrr-control run sys proc dev/pts dev; do
    if mountpoint -q "$root/$relative"; then umount "$root/$relative"; fi
done
rm -f /run/mrr-desktop-started /run/mrr-Xorg.pid /run/mrr-xfce.pid
echo "Desktop session stopped: $root"
