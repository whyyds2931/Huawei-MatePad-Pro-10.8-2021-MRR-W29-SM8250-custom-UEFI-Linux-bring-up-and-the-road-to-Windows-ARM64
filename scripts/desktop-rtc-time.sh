#!/bin/sh
# Translate the PMIC counter using a Linux-only anchor; never sets RTC time.
set -eu
anchor=/run/mrr-desktop-image/etc/mrr-rtc-anchor
rtc=$(cat /sys/class/rtc/rtc0/since_epoch)
case "$rtc" in ''|*[!0-9]*) exit 1 ;; esac
case "${1:-restore}" in
restore)
    read -r saved_rtc saved_unix < "$anchor"
    case "$saved_rtc:$saved_unix" in *[!0-9:]*|:*) exit 1 ;; esac
    test -n "$saved_unix"
    test "$saved_unix" -ge 1577836800
    test "$saved_unix" -le 4102444800
    test "$rtc" -ge "$saved_rtc"
    delta=$((rtc-saved_rtc))
    # Refuse a reset/reprogrammed counter rather than infer an incorrect date.
    test "$delta" -le 315360000
    date -u -s "@$((saved_unix+delta))"
    ;;
save)
    now=$(date +%s)
    test "$now" -ge 1577836800
    test "$now" -le 4102444800
    umask 077
    printf '%s %s\n' "$rtc" "$now" > "$anchor.tmp"
    mv "$anchor.tmp" "$anchor"
    ;;
*) exit 2 ;;
esac
