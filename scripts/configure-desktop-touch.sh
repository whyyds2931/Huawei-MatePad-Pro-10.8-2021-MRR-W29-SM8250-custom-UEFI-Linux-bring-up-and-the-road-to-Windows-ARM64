#!/bin/sh
# Run INSIDE the desktop root as mrr, with its existing session bus exported.
# Settings and files are reversible; this never accesses block devices.
set -eu
test "$(id -u)" = 1000
test -n "${DBUS_SESSION_BUS_ADDRESS:-}"
mkdir -p "$HOME/Desktop"
if [ "$(cat /run/mrr-storage-kind 2>/dev/null || echo ram)" = image ]; then
    rm -f "$HOME/Desktop/MatePad RAM notice.txt"
    cat > "$HOME/Desktop/MatePad storage.txt" <<'EOF'
This Linux desktop uses a 16 GiB image stored alongside HarmonyOS.
Documents and settings inside the image are saved across normal shutdowns.
Use the MatePad safe shutdown action before switching systems.
HarmonyOS factory reset will also erase this Linux image.
EOF
fi
marker="$HOME/.config/mrr-touch-v1-configured"
[ ! -e "$marker" ] || [ "${MRR_TOUCH_RESET:-0}" = 1 ] || exit 0
setprop() {
    channel=$1 property=$2 type=$3 value=$4
    if xfconf-query -c "$channel" -p "$property" >/dev/null 2>&1; then
        xfconf-query -c "$channel" -p "$property" -s "$value"
    else
        xfconf-query -c "$channel" -p "$property" -n -t "$type" -s "$value"
    fi
}
setprop xsettings /Xft/DPI int 192
setprop xsettings /Net/DoubleClickTime int 600
setprop xsettings /Net/DoubleClickDistance int 12
setprop xfwm4 /general/title_font string 'DejaVu Sans Bold 13'
setprop xfce4-panel /panels/panel-1/size uint 52
setprop xfce4-panel /panels/panel-1/icon-size uint 32
setprop xfce4-panel /panels/panel-2/size uint 64
setprop xfce4-panel /panels/panel-2/icon-size uint 48
setprop xfce4-desktop /desktop-icons/icon-size uint 64
setprop thunar /misc-single-click bool true
xset s off
xset -dpms || true
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/Desktop"
cat > "$HOME/.local/bin/mrr-keyboard" <<'EOF'
#!/bin/sh
# Toggle the keyboard in this test desktop. Run as the desktop user.
set -eu
pids=$(pidof matchbox-keyboard || true)
if [ -n "$pids" ]; then
    kill $pids
else
    exec matchbox-keyboard
fi
EOF
chmod 755 "$HOME/.local/bin/mrr-keyboard"
cat > "$HOME/.local/share/applications/mrr-keyboard.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Screen Keyboard
Name[zh_CN]=屏幕键盘
Comment=Show or hide the touch keyboard
Exec=/home/mrr/.local/bin/mrr-keyboard
Icon=input-keyboard
Terminal=false
Categories=Utility;Accessibility;
EOF
cp "$HOME/.local/share/applications/mrr-keyboard.desktop" "$HOME/Desktop/Screen Keyboard.desktop"
chmod 755 "$HOME/Desktop/Screen Keyboard.desktop"
# A visible notice avoids implying RAM files will survive a reboot.
if [ "$(cat /run/mrr-storage-kind 2>/dev/null || echo ram)" != image ] && [ ! -e "$HOME/Desktop/MatePad RAM notice.txt" ]; then
cat > "$HOME/Desktop/MatePad RAM notice.txt" <<'EOF'
This is the current Linux desktop test environment.
Files are stored in RAM and will be lost on reboot.
Use Applications > Accessories > Screen Keyboard to show/hide the keyboard.
Long-term storage is still being validated; HarmonyOS data is read-only.
EOF
fi
touch "$marker"
echo 'Touch settings applied: 192 DPI, larger panels/icons, single-click file opening.'
