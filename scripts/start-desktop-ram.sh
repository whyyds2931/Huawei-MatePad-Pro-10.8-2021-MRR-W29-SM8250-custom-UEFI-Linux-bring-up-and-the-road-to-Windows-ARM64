#!/bin/sh
# Start an already prepared ARM64 Xfce rootfs. Does not mount userdata itself.
set -eu
root=${MRR_DESKTOP_ROOT:-/run/mrr-desktop}
storage=${MRR_DESKTOP_STORAGE:-ram}
renderer=${MRR_DESKTOP_RENDERER:-gpu-full}
case "$renderer" in fbdev|gpu|gpu-shadow|gpu-full) ;; *) echo 'Unknown desktop renderer' >&2; exit 1 ;; esac
case "$root:$storage" in
/run/mrr-desktop:ram|/run/mrr-desktop-image:image) ;;
*) echo 'Unexpected desktop root/storage pair' >&2; exit 1 ;;
esac
[ -x "$root/usr/bin/Xorg" ] && [ -x "$root/usr/bin/xfce4-session" ]
[ ! -e /run/mrr-desktop-started ] || { echo 'Desktop already started'; exit 1; }
[ "$(cat /sys/class/graphics/fb0/name)" = simpledrmdrmfb ]
touchdev=
for event in /sys/class/input/event*; do
    [ "$(cat "$event/device/name")" = 'MRR-W29 GT7382 diagnostic touch' ] || continue
    touchdev=/dev/input/$(basename "$event")
done
if [ -n "$touchdev" ] && [ -c "$touchdev" ]; then
    echo "MRR desktop: touchscreen=$touchdev"
else
    # The display session is useful for recovery even when the optional
    # GT7382 module did not bind.  Keep the shell and Xfce available and let
    # Xorg run without the explicit touch device.
    echo 'MRR desktop: touchscreen missing; continuing without touch' >&2
    touchdev=
fi
# The Xorg libinput backend must receive the canonical evdev path; an alias
# makes its open callback fail to match the path libinput resolves internally.
base_xorg=$root/etc/X11/xorg-mrr.conf
prebuilt_gpu=0
if [ ! -f "$base_xorg" ] && [ -f "$root/etc/X11/xorg-mrr-gpu.conf" ]; then
    # Integrated desktop-v3 images already carry the GPU/modesetting layout.
    # Do not assume the older fbdev template exists.
    base_xorg=$root/etc/X11/xorg-mrr-gpu.conf
    prebuilt_gpu=1
fi
[ -f "$base_xorg" ] || {
    # Recover a complete GPU layout in the overlay when an older desktop
    # image lost its Xorg configuration during an interrupted userdata write.
    mkdir -p "$root/etc/X11"
    cat > "$root/etc/X11/xorg-mrr-gpu.conf" <<'EOF'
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
    Driver "modesetting"
    # MRR-W29 exposes the Adreno as a render-only card1.  The panel remains
    # owned by simpledrm/card0; modesetting must scan out there while glamor
    # uses renderD128 for FD650 acceleration.
    Option "kmsdev" "/dev/dri/card0"
    Option "AccelMethod" "glamor"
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
    base_xorg=$root/etc/X11/xorg-mrr-gpu.conf
    prebuilt_gpu=1
}
[ -f "$base_xorg" ] || { echo 'Xorg configuration is missing' >&2; exit 1; }
if [ -n "$touchdev" ]; then
    sed -i "s@/dev/input/mrr-touch@$touchdev@" "$base_xorg"
    # This sed rewrites the configuration inside the desktop image, so the
    # placeholder is gone after the first boot and the path stays frozen at
    # whatever eventN that boot happened to see.  Input numbering is not
    # stable: the headset-jack card can probe before the GT7382 and push the
    # touchscreen from event3 to event4 (observed on MRR-W29), which silently
    # hands Xorg the jack device as "MRRTouch" and kills touch.  Re-resolve a
    # previously written node every boot.
    sed -i "s@Option \"Device\" \"/dev/input/event[0-9][0-9]*\"@Option \"Device\" \"$touchdev\"@" "$base_xorg"
    if [ -L /dev/input/mrr-touch ]; then
        [ "$(readlink /dev/input/mrr-touch)" = "$touchdev" ]
    else
        ln -s "$touchdev" /dev/input/mrr-touch
    fi
else
    # Remove the explicit libinput stanza when no touch device exists.  With
    # AutoAddDevices disabled, leaving a dead ServerLayout InputDevice can
    # make Xorg abort before it creates the desktop display.
    sed -i '/^Section "InputDevice"$/,/^EndSection$/d; /InputDevice "MRRTouch"/d; s/AutoAddDevices" "false"/AutoAddDevices" "true"/' "$base_xorg"
fi
mkdir -p "$root/dev" "$root/proc" "$root/sys" "$root/run" /dev/pts
mountpoint -q /dev/pts || mount -t devpts -o gid=5,mode=620,ptmxmode=666 devpts /dev/pts
mountpoint -q "$root/dev" || mount --bind /dev "$root/dev"
# /dev/pts is a submount, so bind it explicitly as well.
mkdir -p "$root/dev/pts"
mountpoint -q "$root/dev/pts" || mount --bind /dev/pts "$root/dev/pts"
mountpoint -q "$root/proc" || mount -t proc proc "$root/proc"
mountpoint -q "$root/sys" || mount -t sysfs sysfs "$root/sys"
mountpoint -q "$root/run" || mount -t tmpfs -o size=64m tmpfs "$root/run"
echo "$storage" > "$root/run/mrr-storage-kind"
if [ "$storage" = image ]; then
    mkdir -p /run/mrr-control "$root/run/mrr-control"
    chown 1000:1000 /run/mrr-control
    chmod 700 /run/mrr-control
    mount --bind /run/mrr-control "$root/run/mrr-control"
    mkdir -p "$root/home/mrr/Desktop" "$root/usr/local/bin"
    cat > "$root/home/mrr/Desktop/Return to HarmonyOS.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Return to HarmonyOS
Comment=Save Linux files and restart into HarmonyOS
Exec=/usr/local/bin/mrr-return-harmonyos
Icon=system-reboot
Terminal=false
EOF
    cat > "$root/usr/local/bin/mrr-return-harmonyos" <<'EOF'
#!/bin/sh
printf 'harmonyos\n' > /run/mrr-control/request
EOF
    chmod 755 "$root/usr/local/bin/mrr-return-harmonyos" "$root/home/mrr/Desktop/Return to HarmonyOS.desktop"
    chown 1000:1000 "$root/home/mrr/Desktop/Return to HarmonyOS.desktop"
fi
mkdir -p "$root/run/dbus" "$root/run/user/1000" "$root/etc/udev/rules.d"
mkdir -p "$root/tmp/.ICE-unix"
chmod 1777 "$root/tmp/.ICE-unix"
chmod 700 "$root/run/user/1000"
chown 1000:1000 "$root/run/user/1000"
cat > "$root/etc/udev/rules.d/80-mrr-touch.rules" <<'EOF'
SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="MRR-W29 GT7382 diagnostic touch", ENV{ID_INPUT}="1", ENV{ID_INPUT_TOUCHSCREEN}="1"
EOF
if [ -x "$root/sbin/udevd" ] && [ -x "$root/bin/udevadm" ]; then
    [ -S "$root/run/udev/control" ] || chroot "$root" /sbin/udevd --daemon
    chroot "$root" /bin/udevadm trigger --subsystem-match=input --action=add
    # Blueman reads /dev/rfkill during applet startup. It is in the misc
    # subsystem and predates chroot udev, so input-only coldplug misses it.
    chroot "$root" /bin/udevadm trigger --subsystem-match=misc --sysname-match=rfkill --action=add
    chroot "$root" /bin/udevadm settle --timeout=10
fi
xorg_config=/etc/X11/$(basename "$base_xorg")
set --
if [ "$renderer" = gpu ] || [ "$renderer" = gpu-shadow ] || [ "$renderer" = gpu-full ]; then
    [ -c /dev/dri/renderD128 ] && [ -c /dev/dri/card0 ]
    # The desktop image carries the Mesa/GBM libraries, but older images may
    # not contain the DRI loader directory.  Keep the GPU userspace small by
    # supplying only the validated DRI modules from initramfs and bind-mount
    # them into the (possibly overlay-backed) desktop root.
    gpu_dri=${MRR_GPU_DRI:-/lib/mrr-gpu-userspace/usr/lib/dri}
    if [ ! -f "$root/usr/lib/dri/pl111_dri.so" ] && [ -f "$gpu_dri/pl111_dri.so" ]; then
        mkdir -p "$root/usr/lib/dri"
        mount --bind "$gpu_dri" "$root/usr/lib/dri"
    fi
    [ -f "$root/usr/lib/dri/pl111_dri.so" ]
    # Mesa 25.1's pl111 loader entry selects generic KMSRO. KMSRO detects
    # simpledrm as display-only and uses the separate MSM render node.
    # Scope this workaround to Xorg; do not force a driver on every client.
    if [ "$prebuilt_gpu" = 0 ]; then
        sed -e 's/Driver "fbdev"/Driver "modesetting"/' \
            -e 's@Option "fbdev" "/dev/fb0"@Option "kmsdev" "/dev/dri/card0"\n    Option "AccelMethod" "glamor"@' \
            "$base_xorg" > "$root/etc/X11/xorg-mrr-gpu.conf"
    fi
    if [ "$renderer" = gpu-shadow ]; then
        sed -i '/Option "AccelMethod"/a\    Option "ShadowFB" "true"\n    Option "DoubleShadow" "true"\n    Option "TearFree" "true"\n    Option "PageFlip" "false"' "$root/etc/X11/xorg-mrr-gpu.conf"
    fi
    xorg_config=/etc/X11/xorg-mrr-gpu.conf
    # Some integrated desktop images have a damaged/missing group database;
    # that must not prevent the render-node fallback from running.
    video_gid=$(awk -F: '$1 == "video" {print $3}' "$root/etc/group" 2>/dev/null || true)
    if [ -n "$video_gid" ]; then
        chroot "$root" /bin/busybox addgroup mrr video 2>/dev/null || true
        chown "0:$video_gid" /dev/dri/renderD128
        chmod 660 /dev/dri/renderD128
    else
        # desktop-v3 is intentionally minimal and has no video group.  The
        # Xorg process is still confined to this initramfs session; expose
        # only the render node rather than aborting the validated GPU path.
        chmod 666 /dev/dri/renderD128
    fi
    set -- /usr/bin/env MESA_LOADER_DRIVER_OVERRIDE=pl111
    if [ "${MRR_GPU_ALIGN:-0}" = 1 ]; then
        [ "${MRR_GPU_SYNC:-0}" = 0 ]
        [ -f "$root/usr/local/lib/mrr-kmsro-align.so" ]
        set -- "$@" LD_PRELOAD=/usr/local/lib/mrr-kmsro-align.so
    fi
    if [ "${MRR_GPU_SYNC:-0}" = 1 ]; then
        [ -f "$root/usr/local/lib/mrr-simpledrm-sync.so" ]
        set -- "$@" LD_PRELOAD=/usr/local/lib/mrr-simpledrm-sync.so
        if [ "${MRR_GPU_FULL_DAMAGE:-0}" = 1 ]; then
            set -- "$@" MRR_FULL_DAMAGE=1
        fi
    fi
    if [ "$renderer" = gpu-full ]; then
        # Xorg remains glamor-accelerated, while the shim removes the
        # partial-damage blob from simpledrm atomic commits.  This forces a
        # complete shadow-framebuffer copy on the affected firmware path.
        set -- "$@" MRR_ATOMIC_FULL_DAMAGE=1
        if [ -n "${LD_PRELOAD:-}" ]; then
            set -- "$@" LD_PRELOAD="${LD_PRELOAD}:/usr/local/lib/libmrr-simpledrm-atomic.so"
        else
            set -- "$@" LD_PRELOAD=/usr/local/lib/libmrr-simpledrm-atomic.so
        fi
    fi
fi
if [ "$renderer" = gpu-full ]; then
    gpu_shim=${MRR_GPU_SHIM:-/run/mrr-simpledrm-atomic.so}
    [ -f "$gpu_shim" ]
    mkdir -p "$root/usr/local/lib"
    # BusyBox mount --bind requires the target regular file to exist.  The
    # persistent image may be mounted read-only below an OverlayFS, so create
    # the target in the writable upper layer before binding the shim.
    [ -e "$root/usr/local/lib/libmrr-simpledrm-atomic.so" ] || : > "$root/usr/local/lib/libmrr-simpledrm-atomic.so"
    mount --bind "$gpu_shim" "$root/usr/local/lib/libmrr-simpledrm-atomic.so"
fi
# desktop-v3 normally contains dbus-daemon.  A partially written persistent
# image must not turn a usable GPU/Xorg stack into an initramfs shell merely
# because the optional system bus binary is absent; dbus-run-session below can
# still provide a session bus for Xfce.
if [ ! -S "$root/run/dbus/system_bus_socket" ] && [ -x "$root/usr/bin/dbus-daemon" ]; then
    chroot "$root" /usr/bin/dbus-daemon --system --fork
fi
# The integrated desktop has a single guarded radio starter so NetworkManager
# and bluetoothd share the system D-Bus and are available to the Xfce applets.
# Keep the old bluetooth-only path for older desktop images.
if [ -x "$root/usr/local/bin/mrr-start-radio" ]; then
    MRR_DESKTOP_ROOT="$root" "$root/usr/local/bin/mrr-start-radio"
elif [ -x "$root/usr/lib/bluetooth/bluetoothd" ] && ! pidof bluetoothd >/dev/null; then
    setsid /bin/busybox chroot "$root" /usr/lib/bluetooth/bluetoothd --nodetach \
        > /run/mrr-bluetoothd.log 2>&1 < /dev/null &
fi
cookie=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
chroot "$root" /usr/bin/xauth -f /home/mrr/.Xauthority add :0 . "$cookie"
chown 1000:1000 "$root/home/mrr/.Xauthority"
setsid /bin/busybox chroot "$root" "$@" /usr/bin/Xorg :0 -config "$xorg_config" \
    -auth /home/mrr/.Xauthority -nolisten tcp -noreset vt2 \
    > /run/mrr-Xorg.log 2>&1 < /dev/null &
echo $! > /run/mrr-Xorg.pid
sleep 5
kill -0 "$(cat /run/mrr-Xorg.pid)"
setsid /bin/busybox chroot "$root" /bin/su -s /bin/sh mrr -c \
    'export DISPLAY=:0 XAUTHORITY=/home/mrr/.Xauthority XDG_RUNTIME_DIR=/run/user/1000; if command -v dbus-run-session >/dev/null 2>&1; then exec dbus-run-session -- startxfce4; else exec startxfce4; fi' \
    > /run/mrr-xfce.log 2>&1 < /dev/null &
echo $! > /run/mrr-xfce.pid
touch /run/mrr-desktop-started
echo "Xorg and Xfce started; desktop storage: $storage; requested renderer: $renderer"
