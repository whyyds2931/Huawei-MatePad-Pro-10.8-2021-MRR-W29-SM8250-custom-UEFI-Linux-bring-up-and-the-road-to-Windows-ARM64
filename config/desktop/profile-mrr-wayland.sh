# Wayland defaults for the MRR-W29 Arch build.
#
# Everything here is gated on an active Wayland session, so SSH logins, the
# serial console and tty1 stay unaffected.  No renderer override is set:
# forcing MESA_LOADER_DRIVER_OVERRIDE globally would hide the very fallback
# (llvmpipe) that the Phase 4 gate needs to detect.

if [ -n "${WAYLAND_DISPLAY:-}" ] || [ "${XDG_SESSION_TYPE:-}" = wayland ]; then
    # Qt 6 and GTK applications go native; Xwayland remains available for the
    # few legacy clients that need it.
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"
    export GDK_BACKEND="${GDK_BACKEND:-wayland,x11}"

    # Firefox/Thunderbird are not installed, but a browser is the first thing
    # users add; these are inert when the binaries are absent.
    export MOZ_ENABLE_WAYLAND=1
    export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-auto}"

    # Text input: fcitx5 is installed for CJK input on GTK/X11.  Qt defaults
    # to the built-in virtual keyboard: fcitx5 is not autostarted, and a Qt
    # IM module pointing at a absent daemon means NO on-screen keyboard ever
    # appears in Qt apps (lock screen included) -- observed on real device
    # 2026-11-20.  plasma-keyboard serves Wayland text-input clients via the
    # KWin InputMethod setting in kwinrc.
    export GTK_IM_MODULE="${GTK_IM_MODULE:-fcitx}"
    export QT_IM_MODULE="${QT_IM_MODULE:-qtvirtualkeyboard}"
    export XMODIFIERS="${XMODIFIERS:-@im=fcitx}"
fi
