#!/bin/sh
# Reversible live test for the bounded MRR dual-RT8555 diagnostic driver.
set -eu
bl=/sys/class/backlight/mrr_rt8555_diag
original=$(cat "$bl/brightness")
actual=$(cat "$bl/actual_brightness")
maximum=$(cat "$bl/max_brightness")
[ "$original" = 74 ] && [ "$actual" = 74 ] && [ "$maximum" = 74 ] || {
    echo 'Unexpected inherited brightness; test refused' >&2; exit 1;
}
restore() {
    echo "$original" > "$bl/brightness" || return 1
    restored=$(cat "$bl/actual_brightness") || return 1
    [ "$restored" = "$original" ] || return 1
    echo "RESTORED requested=$original actual=$restored"
}
finish() {
    result=$?
    trap - EXIT
    if ! restore; then
        echo 'RESTORE FAILED' >&2
        result=1
    fi
    exit "$result"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
for pair in '37 37' '48 47' '74 74'; do
    set -- $pair
    echo "$1" > "$bl/brightness"
    observed=$(cat "$bl/actual_brightness")
    echo "requested=$1 actual=$observed expected=$2"
    [ "$observed" = "$2" ]
    sleep 8
done
for invalid in 0 75; do
    if (echo "$invalid" > "$bl/brightness") 2>/dev/null; then
        echo "Unexpected acceptance of brightness=$invalid" >&2; exit 1
    fi
    [ "$(cat "$bl/actual_brightness")" = 74 ]
    [ "$(cat "$bl/brightness")" = 74 ]
    echo "rejected brightness=$invalid, both remain 74"
done
if (echo 4 > "$bl/bl_power") 2>/dev/null; then
    echo 'Unexpected acceptance of unvalidated power-off' >&2; exit 1
fi
[ "$(cat "$bl/bl_power")" = 0 ]
[ "$(cat "$bl/actual_brightness")" = 74 ]
echo 'rejected unvalidated power-off; still on at 74'
