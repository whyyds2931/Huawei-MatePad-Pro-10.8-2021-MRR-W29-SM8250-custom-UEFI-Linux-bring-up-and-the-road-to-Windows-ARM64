#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
root=/home/whyyds/mrr-gpu-userspace
out=$repo/out/radio-audio
test "$EUID" = 0
test -x "$root/usr/sbin/NetworkManager"
test -x "$root/usr/bin/blueman-manager"
test -f "$root/usr/lib/libpulse.so.0"
test -f "$root/usr/lib/libpulse-mainloop-glib.so.0"
test -x "$root/usr/lib/polkit-1/polkitd"
mkdir -p "$root/etc/NetworkManager/conf.d"
cat > "$root/etc/NetworkManager/conf.d/90-mrr-test.conf" <<'EOF'
[main]
plugins=keyfile
hostname-mode=none
[device]
wifi.scan-rand-mac-address=yes
[connection]
wifi.cloned-mac-address=random
EOF
# Alpine's supplied policy grants network control to plugdev membership.
chroot "$root" /usr/sbin/addgroup mrr plugdev
chroot "$root" /sbin/apk info -v > "$out/radio-desktop-packages.txt"
tar --one-file-system --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
    --exclude='./run/*' --exclude='./tmp/*' --exclude='./usr/include' \
    --exclude='./usr/lib/gcc' --exclude='./usr/libexec/gcc' \
    --exclude='./usr/aarch64-alpine-linux-musl' --exclude='./var/cache/apk/*' \
    -C "$root" -czf "$out/alpine-radio-desktop.tar.gz" .
sha256sum "$out/alpine-radio-desktop.tar.gz" > "$out/alpine-radio-desktop.tar.gz.sha256"
du -h "$out/alpine-radio-desktop.tar.gz"
