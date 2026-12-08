#!/usr/bin/env bash
# Build in WSL ext4 as root; output is a portable archive, never a block device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="${DESKTOP_WORK:-/home/whyyds/mrr-desktop-build}"
OUT="${DESKTOP_OUT:-$ROOT/out/desktop-v1}"
VERSION=3.22.1
MIRROR="${ALPINE_MIRROR:-https://dl-cdn.alpinelinux.org/alpine}"
BASE="$MIRROR/v3.22/releases/aarch64"
ARCHIVE="alpine-minirootfs-$VERSION-aarch64.tar.gz"
[[ $EUID == 0 && "$WORK" == /home/* && "$WORK" != *'..'* ]] || {
    echo 'Run as root with a dedicated /home build directory' >&2; exit 1;
}
mkdir -p "$WORK/downloads" "$OUT"
cd "$WORK/downloads"
curl -fL --retry 3 --connect-timeout 15 --max-time 300 -o "$ARCHIVE" "$BASE/$ARCHIVE"
curl -fL --retry 3 --connect-timeout 15 --max-time 60 -o "$ARCHIVE.sha256" "$BASE/$ARCHIVE.sha256"
sha256sum -c "$ARCHIVE.sha256"
if [[ ! -d "$WORK/root" ]]; then
    mkdir "$WORK/root"
    tar -xzf "$ARCHIVE" -C "$WORK/root"
fi
cp /etc/resolv.conf "$WORK/root/etc/resolv.conf"
cat > "$WORK/root/etc/apk/repositories" <<EOF
$MIRROR/v3.22/main
$MIRROR/v3.22/community
EOF
chroot "$WORK/root" /bin/sh -c 'uname -m; apk --print-arch'
chroot "$WORK/root" /sbin/apk add --no-cache \
    alpine-base xorg-server xf86-video-fbdev xf86-input-libinput xf86-input-evdev \
    xinit xauth xrandr xfce4-session xfwm4 xfce4-panel xfdesktop xfce4-settings \
    thunar xfce4-terminal dbus font-dejavu adwaita-icon-theme mousepad \
    util-linux eudev matchbox-keyboard xset xinput tzdata \
    networkmanager networkmanager-cli networkmanager-tui networkmanager-wifi \
    network-manager-applet blueman bluez bluez-btmgmt bluez-deprecated \
    wpa_supplicant libpulse polkit
chroot "$WORK/root" /bin/sh -c 'id mrr >/dev/null 2>&1 || adduser -D -u 1000 mrr'
mkdir -p "$WORK/root/usr/local/bin" "$WORK/root/home/mrr/.config/autostart"
cp "$ROOT/scripts/configure-desktop-touch.sh" "$WORK/root/usr/local/bin/mrr-configure-touch"
chmod 755 "$WORK/root/usr/local/bin/mrr-configure-touch"
# Keep the GPU damage workaround optional.  The default fbdev desktop does
# not load it; gpu-full selects it explicitly at runtime.
if [[ -f "$ROOT/out/gpu-damage-shim/libmrr-simpledrm-atomic.so" ]]; then
    install -D -m 0644 \
        "$ROOT/out/gpu-damage-shim/libmrr-simpledrm-atomic.so" \
        "$WORK/root/usr/local/lib/libmrr-simpledrm-atomic.so"
fi
cat > "$WORK/root/home/mrr/.config/autostart/mrr-touch-settings.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=MatePad touch settings
Exec=/usr/local/bin/mrr-configure-touch
OnlyShowIn=XFCE;
EOF
mkdir -p "$WORK/root/etc/X11" "$WORK/root/home/mrr/.config/xfce4/xfconf/xfce-perchannel-xml"
cat > "$WORK/root/etc/X11/xorg-mrr.conf" <<'EOF'
Section "ServerFlags"
    Option "AutoAddDevices" "false"
    Option "AutoAddGPU" "false"
    Option "BlankTime" "0"
    Option "StandbyTime" "0"
    Option "SuspendTime" "0"
    Option "OffTime" "0"
EndSection
Section "Device"
    Identifier "MRRFramebuffer"
    Driver "fbdev"
    Option "fbdev" "/dev/fb0"
EndSection
Section "Screen"
    Identifier "MRRScreen"
    Device "MRRFramebuffer"
    DefaultDepth 24
EndSection
Section "InputDevice"
    Identifier "MRRTouch"
    Driver "libinput"
    Option "Device" "/dev/input/mrr-touch"
EndSection
Section "ServerLayout"
    Identifier "MRRLayout"
    Screen "MRRScreen"
    InputDevice "MRRTouch" "CorePointer"
EndSection
EOF
# Keep compositor and all automatic screen power management disabled at this stage.
cat > "$WORK/root/home/mrr/.config/xfce4/xfconf/xfce-perchannel-xml/xfwm4.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0"><property name="general" type="empty"><property name="use_compositing" type="bool" value="false"/></property></channel>
EOF
cat > "$WORK/root/home/mrr/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0"><property name="Xft" type="empty"><property name="DPI" type="int" value="144"/></property></channel>
EOF
chroot "$WORK/root" /bin/sh -c 'chown -R mrr:mrr /home/mrr; dbus-uuidgen --ensure; apk info -v' > "$OUT/packages.txt"
tar --one-file-system --exclude='./proc/*' --exclude='./sys/*' --exclude='./dev/*' \
    --exclude='./run/*' -C "$WORK/root" -czf "$OUT/alpine-xfce-aarch64.tar.gz" .
sha256sum "$OUT/alpine-xfce-aarch64.tar.gz" > "$OUT/sha256.txt"
du -sh "$WORK/root" "$OUT/alpine-xfce-aarch64.tar.gz"
