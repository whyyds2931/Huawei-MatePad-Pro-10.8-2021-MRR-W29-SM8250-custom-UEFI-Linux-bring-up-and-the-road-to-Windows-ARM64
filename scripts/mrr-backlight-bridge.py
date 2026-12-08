#!/usr/bin/env python3
"""Bridge KDE brightness UI to the paired RT8555 backlight sysfs.

Two input paths are covered:
1. org.kde.ScreenBrightness (the status-bar brightness slider, Plasma 6):
   polled every 500 ms; if its Brightness property drifts from sysfs (the
   slider sometimes misses the final value), write the mapped value.
2. org.kde.Solid.PowerManagement BrightnessControl: legacy brightnessChanged
   signal path, kept for compatibility.

Runs as mrr (autostart). The backlight sysfs files are made writable by a
udev rule. bl_power is restored to 0 before writing in case DPMS powered the
backlight down (kernel-side unbind makes this a no-op normally, kept as a
safety net).
"""
import sys

import gi
gi.require_version("Gio", "2.0")
from gi.repository import GLib, Gio

MAX_UI = 10000
BL_DIR = "/sys/class/backlight/mrr_rt8555_diag"
BL_POWER = BL_DIR + "/bl_power"
BL_BRIGHTNESS = BL_DIR + "/brightness"

SB = "org.kde.ScreenBrightness"
SB_PATH = "/org/kde/ScreenBrightness/display0"
SB_IFACE = "org.kde.ScreenBrightness.Display"

session_bus = None


def read_sysfs(path):
    try:
        with open(path, "r") as f:
            return int(f.read().strip())
    except Exception:
        return None


def write_sysfs(path, value):
    try:
        with open(path, "w") as f:
            f.write(str(value))
        return True
    except Exception as exc:
        print("write {} failed: {}".format(path, exc), file=sys.stderr)
        return False


def set_backlight(ui_value):
    max_sysfs = read_sysfs(BL_DIR + "/max_brightness") or 910
    # The RT8555 driver intentionally rejects zero; keep the panel powered
    # and let DPMS handle a real display-off transition.
    v = round(int(ui_value) * max_sysfs / MAX_UI)
    v = max(1, min(max_sysfs, v))

    power = read_sysfs(BL_POWER)
    if power not in (None, 0):
        write_sysfs(BL_POWER, 0)

    write_sysfs(BL_BRIGHTNESS, v)


def get_sb_brightness():
    try:
        r = session_bus.call_sync(
            SB, SB_PATH, "org.freedesktop.DBus.Properties", "Get",
            GLib.Variant("(ss)", (SB_IFACE, "Brightness")),
            GLib.VariantType("(v)"),
            Gio.DBusCallFlags.NONE, 1000, None)
        return r.unpack()[0]
    except Exception:
        return None


def on_pd_signal(_conn, _sender, _path, _iface, signal, params, _user_data):
    if signal == "brightnessChanged":
        try:
            set_backlight(params.unpack()[0])
        except Exception:
            pass


def poll_sb():
    sb = get_sb_brightness()
    if sb is not None:
        max_sysfs = read_sysfs(BL_DIR + "/max_brightness") or 910
        expected = max(1, round(int(sb) * max_sysfs / MAX_UI))
        current = read_sysfs(BL_BRIGHTNESS)
        if current != expected:
            set_backlight(sb)
    return True  # keep polling


def main():
    global session_bus
    # The paired driver is controlled natively by PowerDevil. A second
    # brightness writer fights DPMS and can resurrect a deliberately blanked
    # display. mrr-display-backlight.service synchronizes only display power.
    if read_sysfs(BL_DIR + "/max_brightness") is not None:
        print("Paired RT8555: native brightness; legacy bridge disabled", file=sys.stderr)
        return
    session_bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)

    session_bus.signal_subscribe(
        None,
        "org.kde.Solid.PowerManagement.Actions.BrightnessControl",
        "brightnessChanged",
        "/org/kde/Solid/PowerManagement/Actions/BrightnessControl",
        None,
        Gio.DBusSignalFlags.NONE,
        on_pd_signal,
        None,
    )

    # Poll ScreenBrightness to catch the status-bar slider's final value.
    GLib.timeout_add(500, poll_sb)
    poll_sb()

    loop = GLib.MainLoop()
    loop.run()


if __name__ == "__main__":
    main()
