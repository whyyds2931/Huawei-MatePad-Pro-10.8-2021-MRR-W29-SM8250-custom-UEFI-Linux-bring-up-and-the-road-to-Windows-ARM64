#!/usr/bin/env bash
# Build a new desktop root containing the validated radio userspace and GPU tools.
# This only creates host-side files; it never mounts or writes tablet userdata.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_ROOT="${MRR_DESKTOP_SOURCE_ROOT:-/home/whyyds/mrr-desktop-image-v2/root}"
RADIO_ROOT="${MRR_RADIO_ROOT:-/home/whyyds/mrr-gpu-userspace}"
RADIO_ARCHIVE="${MRR_RADIO_ARCHIVE:-$ROOT/out/stable-v1/desktop-addons/alpine-radio-desktop.tar.gz}"
OUT_ROOT="${MRR_DESKTOP_ADDONS_ROOT:-/home/whyyds/mrr-desktop-image-v3/root}"
GPU_SOURCE="${MRR_GPU_SOURCE:-$ROOT/out/stable-v1/desktop-addons/gpu-tests}"

[[ $EUID == 0 ]] || { echo 'Run as root in WSL' >&2; exit 1; }
[[ -d "$SOURCE_ROOT" ]] || { echo "missing desktop root: $SOURCE_ROOT" >&2; exit 1; }
[[ -x "$RADIO_ROOT/usr/sbin/NetworkManager" ]] || { echo "missing radio userspace: $RADIO_ROOT" >&2; exit 1; }
[[ -x "$RADIO_ROOT/usr/bin/blueman-manager" ]] || { echo 'Blueman is missing from radio userspace' >&2; exit 1; }
[[ -d "$GPU_SOURCE" ]] || { echo "missing GPU test directory: $GPU_SOURCE" >&2; exit 1; }

rm -rf -- "$OUT_ROOT"
mkdir -p "$OUT_ROOT"
cp -a "$SOURCE_ROOT/." "$OUT_ROOT/"
# The radio archive contains NetworkManager, BlueZ/Blueman, wpa_supplicant,
# PulseAudio and polkit.  Skip files already present in desktop-v2: the two
# Alpine roots share the same base files, and replacing a running WSL binary
# can fail with ETXTBSY.  The package-specific files are absent and are added.
if [[ -s "$RADIO_ARCHIVE" ]]; then
    tar -xzf "$RADIO_ARCHIVE" -C "$OUT_ROOT" --skip-old-files
else
    echo "radio archive missing: $RADIO_ARCHIVE" >&2
    exit 1
fi

mkdir -p "$OUT_ROOT/usr/local/bin" "$OUT_ROOT/usr/local/share/mrr-gpu-tests"
for test in mrr-gpu-render-test mrr-gpu-scanout-test mrr-gpu-scanout-test2; do
    [[ -x "$GPU_SOURCE/$test" ]] || { echo "missing GPU test: $test" >&2; exit 1; }
    install -m 0755 "$GPU_SOURCE/$test" "$OUT_ROOT/usr/local/share/mrr-gpu-tests/$test"
    install -m 0755 "$GPU_SOURCE/$test" "$OUT_ROOT/usr/local/bin/$test"
done

mkdir -p "$OUT_ROOT/etc/NetworkManager/conf.d" "$OUT_ROOT/etc/polkit-1/rules.d"
cat > "$OUT_ROOT/etc/NetworkManager/conf.d/90-mrr-wifi.conf" <<'EOF'
[main]
plugins=keyfile
hostname-mode=none
[device]
wifi.scan-rand-mac-address=yes
[connection]
wifi.cloned-mac-address=random
EOF
cat > "$OUT_ROOT/etc/polkit-1/rules.d/49-mrr-desktop.rules" <<'EOF'
polkit.addRule(function(action, subject) {
    if (subject.isInGroup("plugdev") &&
        (action.id.indexOf("org.freedesktop.NetworkManager.") === 0 ||
         action.id.indexOf("org.bluez.") === 0)) {
        return polkit.Result.YES;
    }
});
EOF

# NetworkManager and Blueman use the same unprivileged desktop account.
chroot "$OUT_ROOT" /sbin/addgroup mrr plugdev 2>/dev/null || true
chroot "$OUT_ROOT" /sbin/addgroup mrr video 2>/dev/null || true

cat > "$OUT_ROOT/usr/local/bin/mrr-start-radio" <<'EOF'
#!/bin/sh
set -eu
root=${MRR_DESKTOP_ROOT:-/run/mrr-desktop-image}
case "$root" in /run/mrr-desktop|/run/mrr-desktop-image) ;; *) exit 2 ;; esac
mkdir -p "$root/run/NetworkManager" "$root/run/dbus"
if [ -x "$root/usr/sbin/NetworkManager" ] && ! pidof NetworkManager >/dev/null 2>&1; then
    setsid /bin/busybox chroot "$root" /usr/sbin/NetworkManager --no-daemon \
        > /run/mrr-networkmanager.log 2>&1 < /dev/null &
fi
if [ -x "$root/usr/lib/bluetooth/bluetoothd" ] && ! pidof bluetoothd >/dev/null 2>&1; then
    setsid /bin/busybox chroot "$root" /usr/lib/bluetooth/bluetoothd --nodetach \
        > /run/mrr-bluetoothd.log 2>&1 < /dev/null &
fi
EOF
chmod 0755 "$OUT_ROOT/usr/local/bin/mrr-start-radio"

cat > "$OUT_ROOT/usr/local/bin/mrr-start-radio-applets" <<'EOF'
#!/bin/sh
set -eu
command -v nm-applet >/dev/null 2>&1 && nm-applet --sm-disable >/run/mrr-nm-applet.log 2>&1 &
command -v blueman-applet >/dev/null 2>&1 && blueman-applet >/run/mrr-blueman-applet.log 2>&1 &
EOF
chmod 0755 "$OUT_ROOT/usr/local/bin/mrr-start-radio-applets"

mkdir -p "$OUT_ROOT/etc/xdg/autostart" "$OUT_ROOT/usr/share/applications" "$OUT_ROOT/home/mrr/Desktop"
cat > "$OUT_ROOT/etc/xdg/autostart/mrr-radio-applets.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=MatePad wireless applets
Comment=NetworkManager and Blueman tray controls
Exec=/usr/local/bin/mrr-start-radio-applets
OnlyShowIn=XFCE;
X-GNOME-Autostart-enabled=true
EOF
cat > "$OUT_ROOT/usr/share/applications/mrr-network-manager.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Wi-Fi and Network
Comment=Manage Wi-Fi, DHCP and saved connections
Exec=nm-connection-editor
Icon=network-wireless
Terminal=false
Categories=Network;Settings;
EOF
cat > "$OUT_ROOT/usr/share/applications/mrr-network-tui.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Wi-Fi (text mode)
Comment=NetworkManager text interface
Exec=xfce4-terminal --title=Wi-Fi-and-Network --command=nmtui
Icon=network-wireless
Terminal=false
Categories=Network;Settings;
EOF
cat > "$OUT_ROOT/usr/share/applications/mrr-bluetooth-manager.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Bluetooth Manager
Comment=Scan and manage Bluetooth devices
Exec=blueman-manager
Icon=bluetooth
Terminal=false
Categories=Network;Settings;
EOF

cat > "$OUT_ROOT/usr/share/applications/mrr-gpu-render-test.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=GPU render test
Comment=Adreno 650 GLES render and readback check
Exec=xfce4-terminal --hold --title=GPU-render-test --command=/usr/local/bin/mrr-gpu-render-test
Icon=video-display
Terminal=false
Categories=Graphics;System;
EOF
cat > "$OUT_ROOT/usr/share/applications/mrr-gpu-scanout-test.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=GPU scanout test
Comment=Adreno 650 GBM/KMSRO scanout check
Exec=xfce4-terminal --hold --title=GPU-scanout-test --command=/usr/local/bin/mrr-gpu-scanout-test
Icon=video-display
Terminal=false
Categories=Graphics;System;
EOF
cat > "$OUT_ROOT/usr/share/applications/mrr-gpu-submit-test.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=GPU scanout stress test
Comment=Adreno 650 repeated scanout/readback check
Exec=xfce4-terminal --hold --title=GPU-scanout-stress --command=/usr/local/bin/mrr-gpu-scanout-test2
Icon=video-display
Terminal=false
Categories=Graphics;System;
EOF

for item in \
  mrr-network-manager.desktop mrr-network-tui.desktop \
  mrr-bluetooth-manager.desktop mrr-gpu-render-test.desktop \
  mrr-gpu-scanout-test.desktop mrr-gpu-submit-test.desktop; do
    cp -f "$OUT_ROOT/usr/share/applications/$item" "$OUT_ROOT/home/mrr/Desktop/$item"
done
chroot "$OUT_ROOT" /bin/sh -c 'chown -R mrr:mrr /home/mrr/Desktop; chmod 0755 /home/mrr/Desktop/*.desktop'

cat > "$OUT_ROOT/etc/mrr-desktop-addons" <<'EOF'
MRR stable-v1 desktop add-ons
NetworkManager + nmcli/nmtui + nm-applet
BlueZ + Blueman + bluetoothd
Adreno 650 render/scanout/submit tests
EOF

for path in \
  "$OUT_ROOT/usr/sbin/NetworkManager" \
  "$OUT_ROOT/usr/bin/nmcli" \
  "$OUT_ROOT/usr/bin/nmtui" \
  "$OUT_ROOT/usr/bin/blueman-manager" \
  "$OUT_ROOT/usr/lib/bluetooth/bluetoothd" \
  "$OUT_ROOT/usr/local/bin/mrr-gpu-render-test" \
  "$OUT_ROOT/usr/local/bin/mrr-gpu-scanout-test"; do
    [[ -x "$path" ]] || { echo "integration check failed: $path" >&2; exit 1; }
done
echo "integrated desktop root: $OUT_ROOT"
