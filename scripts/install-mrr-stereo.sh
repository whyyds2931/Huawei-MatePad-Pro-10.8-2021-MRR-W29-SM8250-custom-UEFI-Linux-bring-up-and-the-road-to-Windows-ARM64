#!/bin/sh
# Run as root on the MRR Linux rootfs. No kernel/firmware/partition writes.
# Usage: sh install-mrr-stereo.sh SPEAKERS_CONFIG PCM_FORMAT_CONFIG [desktop-user]
set -eu
config=${1:?Pass config/pipewire/90-mrr-speakers.conf}
format_config=${2:?Pass config/wireplumber/90-mrr-pcm-format.conf}
desktop_user=${3:-mrr}
test "$(id -u)" = 0
test -s "$config"
test -s "$format_config"
desktop_uid=$(id -u "$desktop_user")
u() {
    runuser -u "$desktop_user" -- env XDG_RUNTIME_DIR="/run/user/$desktop_uid" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$desktop_uid/bus" "$@"
}
raw=alsa_output.platform-sound.pro-output-0
u pactl list short sinks | grep -F "$raw" >/dev/null
grep -q 'huawei,mrr-kona-snd' /sys/firmware/devicetree/base/sound/compatible
target=/etc/pipewire/pipewire.conf.d/90-mrr-speakers.conf
format_target=/etc/wireplumber/wireplumber.conf.d/90-mrr-pcm-format.conf
mkdir -p /var/lib/mrr-audio-backups /etc/pipewire/pipewire.conf.d /etc/wireplumber/wireplumber.conf.d
backup=$(mktemp -d /var/lib/mrr-audio-backups/stereo.XXXXXX)
u pactl list sinks > "$backup/sinks-before.txt"
u pactl get-default-sink > "$backup/default-before.txt"
if test -e "$target"; then cp -p "$target" "$backup/90-mrr-speakers.conf"; fi
if test -e "$format_target"; then cp -p "$format_target" "$backup/90-mrr-pcm-format.conf"; fi
install -m 644 "$config" "$target"
install -m 644 "$format_config" "$format_target"
u systemctl --user restart pipewire pipewire-pulse wireplumber
ready=0
for attempt in 1 2 3 4 5; do
    sleep 1
    if u pactl list short sinks | grep -w mrr_speakers >/dev/null &&
       u pactl list short sinks | grep -F "$raw" | grep -q 's16le 4ch 48000Hz'; then
        ready=1; break
    fi
done
if test "$ready" != 1; then
    if test -e "$backup/90-mrr-speakers.conf"; then
        cp -p "$backup/90-mrr-speakers.conf" "$target"
    else
        rm -f "$target"
    fi
    if test -e "$backup/90-mrr-pcm-format.conf"; then
        cp -p "$backup/90-mrr-pcm-format.conf" "$format_target"
    else
        rm -f "$format_target"
    fi
    u systemctl --user restart pipewire pipewire-pulse wireplumber
    echo "Stereo sink failed to load; config restored. Backup: $backup" >&2
    exit 1
fi
u pactl set-default-sink mrr_speakers
u pactl set-sink-volume "$raw" 100%
u pactl set-sink-mute "$raw" 0
if ! test -e "$backup/90-mrr-speakers.conf"; then
    u pactl set-sink-volume mrr_speakers 70%
    u pactl set-sink-mute mrr_speakers 0
fi
u pactl list short sinks
echo "Installed. Backup: $backup"
