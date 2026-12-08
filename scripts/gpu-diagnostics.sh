#!/bin/sh
# Runs in RAM; only the existing guarded ESP logger persists diagnostics.
mkdir -p /run
sleep 8
{
  echo 'MRR v21 GPU/keys diagnostic; no userdata mount or audio playback'
  uname -a
  cat /proc/bus/input/devices
  ls -l /dev/dri
  cat /sys/kernel/debug/devices_deferred
  timeout 30 /bin/mrr-gpu-probe
  echo "gpu probe exit: $?"
  dmesg | tail -160
} > /run/gpu-probe.txt 2>&1
cat /run/gpu-probe.txt > /dev/console
