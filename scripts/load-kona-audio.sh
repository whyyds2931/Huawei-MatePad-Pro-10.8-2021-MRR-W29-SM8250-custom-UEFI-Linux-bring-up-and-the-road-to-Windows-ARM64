#!/bin/sh
# Manually probe the MRR-W29 Kona audio graph after the desktop is stable.
# This is intentionally opt-in: audio probe failures must not block boot.
set -u

LOGDIR=${1:-/run/mrr-kona-audio}
MOD=${KONA_AUDIO_MODULE:-/lib/modules/snd-soc-mrr-kona.ko}
mkdir -p "$LOGDIR"

{
  echo "=== MRR-W29 Kona audio probe $(date -Iseconds 2>/dev/null || date) ==="
  uname -a
  echo '-- before --'
  cat /proc/asound/cards 2>&1 || true
  dmesg | tail -80 2>&1 || true
  echo '-- module --'
  if [ -r "$MOD" ]; then
    if command -v modprobe >/dev/null 2>&1; then
      modprobe "$MOD" 2>&1 || insmod "$MOD" 2>&1 || true
    else
      insmod "$MOD" 2>&1 || true
    fi
  else
    echo "missing module: $MOD"
  fi
  sleep 3
  echo '-- after --'
  cat /proc/asound/cards 2>&1 || true
  cat /proc/asound/pcm 2>&1 || true
  for dev in /sys/bus/soundwire/devices/*; do
    [ -e "$dev" ] || continue
    basename "$dev" 2>/dev/null || echo "$dev"
  done
  dmesg | tail -160 2>&1 || true
} >"$LOGDIR/probe.log" 2>&1

echo "Kona audio probe log: $LOGDIR/probe.log"
