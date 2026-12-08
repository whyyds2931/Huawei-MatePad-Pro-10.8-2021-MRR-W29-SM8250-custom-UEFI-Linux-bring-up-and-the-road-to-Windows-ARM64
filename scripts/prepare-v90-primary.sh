#!/bin/sh
# v90 Primary TDM PREPARE experiment helper.
#
# This script is intentionally non-flashing and non-rebooting.  It does not
# write an ALSA control and does not change any TDM parameter.  Copy it and a
# reviewed PREPARE-only probe to the device, then invoke with RUN_PROBE=1.
set -u

DEVICE=${DEVICE:-/dev/snd/pcmC0D0p}
PROBE=${PROBE:-/data/local/tmp/pcm-prepare-v90}
LOG_ROOT=${LOG_ROOT:-/data/local/tmp/v90-primary-logs}
STAMP=$(date +%Y%m%d-%H%M%S)
LOG_DIR="$LOG_ROOT/$STAMP"
mkdir -p "$LOG_DIR"
exec >"$LOG_DIR/experiment.log" 2>&1

echo "v90 Primary TDM PREPARE experiment"
echo "timestamp=$STAMP"
echo "device=$DEVICE"
echo "expected_dai_id=24 (0x18)"
echo "expected_afe_port=0x9000"
echo "expected_tdm_group=0x9100"
echo "expected_rate=48000 channels=4 bit_width=32 slot_width=32 slots=4 rx_mask=0x0f"
echo "expected_sync_mode=2 sync_source=1 data_format=0 data_delay=1 channel_map=0,1,2,3"

echo '--- build/runtime identity ---'
date
uname -a
cat /proc/cmdline 2>/dev/null || true
cat /proc/version 2>/dev/null || true

echo '--- ALSA inventory ---'
cat /proc/asound/cards 2>/dev/null || true
cat /proc/asound/pcm 2>/dev/null || true
ls -l "$DEVICE" 2>/dev/null || true

echo '--- route state (read-only) ---'
if command -v amixer >/dev/null 2>&1; then
    amixer -c 0 scontents 2>/dev/null | grep -Ei 'PRIMARY|TERTIARY|MultiMedia1|TDM' || true
else
    echo 'amixer unavailable; route was not changed'
fi

echo '--- pre-test dmesg ---'
dmesg >"$LOG_DIR/dmesg-before.log" 2>&1 || true

if [ "${RUN_PROBE:-0}" != 1 ]; then
    echo 'RUN_PROBE is not 1; no PCM ioctl was issued.'
    echo "Review this log, then run: RUN_PROBE=1 PROBE=$PROBE $0"
    exit 0
fi

if [ ! -x "$PROBE" ]; then
    echo "ERROR: PREPARE-only probe not found or not executable: $PROBE"
    echo 'No PCM ioctl was issued.'
    exit 2
fi

echo '--- PREPARE probe ---'
echo "command: $PROBE $DEVICE"
"$PROBE" "$DEVICE" 2>&1
PROBE_RC=$?
echo "probe_exit=$PROBE_RC"

echo '--- post-test dmesg ---'
dmesg >"$LOG_DIR/dmesg-after.log" 2>&1 || true
echo '--- v90 signatures ---'
grep -Ei 'PRIMARY_TDM_RX_0|AFE port 0x9000|port 24|group.?0x9100|GROUP_DEVICE|TDM_CONFIG|slot.?mapping|DEVICE_START|AFE enable|returned error|ASoC error' \
    "$LOG_DIR/dmesg-before.log" "$LOG_DIR/dmesg-after.log" || true

echo '--- required return-value fields ---'
for key in 'AFE enable' 'TDM_CONFIG' 'slot mapping' 'DEVICE_START'; do
    echo "[$key]"
    grep -i "$key" "$LOG_DIR/dmesg-after.log" || echo 'not emitted by this kernel build'
done

echo "logs=$LOG_DIR"
exit "$PROBE_RC"
