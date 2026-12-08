#!/usr/bin/env bash
# Build a small Alpine aarch64 initramfs for the first MRR-W29 boot.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
OUT_INITRD="${INITRD:-$OUT/initramfs.img}"
ALPINE_VERSION="${ALPINE_VERSION:-3.22.1}"
ALPINE_URL="${ALPINE_URL:-https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/aarch64/alpine-minirootfs-${ALPINE_VERSION}-aarch64.tar.gz}"
WORK="${TMPDIR:-/tmp}/mrr-w29-initrd.$$"
trap 'rm -rf "$WORK"' EXIT

command -v curl >/dev/null || { echo "error: curl is required" >&2; exit 1; }
command -v cpio >/dev/null || { echo "error: cpio is required" >&2; exit 1; }
command -v gzip >/dev/null || { echo "error: gzip is required" >&2; exit 1; }
mkdir -p "$WORK/root" "$(dirname "$OUT_INITRD")"
command -v "${CROSS_COMPILE}gcc" >/dev/null || { echo 'error: AArch64 cross compiler required' >&2; exit 1; }
curl --fail --location --retry 3 --connect-timeout 10 --max-time 300 \
  --output "$WORK/alpine.tar.gz" "$ALPINE_URL"
tar -xzf "$WORK/alpine.tar.gz" -C "$WORK/root"
cat > "$WORK/root/init" <<'EOF'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t tmpfs tmpfs /run 2>/dev/null || true
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null || true
if [ -r /usr/share/consolefonts/mrr.psf ]; then
  setfont -C /dev/tty1 /usr/share/consolefonts/mrr.psf 2>/dev/null || true
fi
printf '\033[2J\033[H' > /dev/tty1
echo "MRR-W29 Linux bring-up initramfs"
# GT7382 was identified on this exact bus on v11. The diagnostic input
# driver preserves firmware configuration and polls only while evdev is open.
/bin/mrr-start-touch > /run/touch-init.txt 2>&1 &
# Keep a short hardware-key trace in RAM for bring-up of the PMIC key paths.
if [ -x /bin/mrr-read-keys ]; then
  /bin/mrr-read-keys > /run/key-events.txt 2>&1 &
fi
# Preserve evidence in RAM and never let PID 1 exit on console EOF.
# The optional persistence helper only mounts the identified test patch ESP.
dmesg > /run/dmesg-boot.txt
cat /proc/cmdline > /run/cmdline.txt
# Frequent diagnostic snapshots stay in RAM. Do not open /dev/watchdog: the kernel
# handles an already-running firmware watchdog until userspace takes it over.
(
  while :; do
    dmesg > /run/dmesg-current.txt
    cat /sys/kernel/debug/devices_deferred > /run/devices-deferred.txt 2>/dev/null || true
    ls /sys/class/udc > /run/udc.txt 2>/dev/null || true
    {
      cat /proc/uptime
      for w in /sys/class/watchdog/watchdog*; do
        [ -d "$w" ] || continue
        echo "$w"
        for key in identity state status bootstatus timeout timeleft; do
          [ -r "$w/$key" ] || continue
          printf '%s: ' "$key"
          cat "$w/$key" 2>/dev/null || true
        done
      done
    } > /run/watchdog.txt
    sleep 5
  done
) &
# Persist to the disposable test ESP only after strict partition/layout checks.
# Each snapshot unmounts immediately; nothing is written to Android userdata.
(
  while :; do
    if /bin/mrr-save-diag > /run/persist-status.txt 2>&1; then
      cat /run/persist-status.txt > /dev/console
    else
      echo 'MRR diagnostic: test ESP not saved; retry in 30s' > /dev/console
    fi
    sleep 30
  done
) &
# USB g_serial is built into the kernel. It exposes ttyGS0 once a UDC binds.
# getty gives the diagnostic shell a controlling terminal; no network login.
(
  while :; do
    if [ -c /dev/ttyGS0 ]; then
      /sbin/getty -L -n -l /bin/mrr-serial-shell 115200 ttyGS0 vt100
    fi
    sleep 2
  done
) &
while :; do
  /bin/sh </dev/console >/dev/console 2>&1
  echo "Console exited; PID 1 remains alive. Logs: /run/dmesg-boot.txt" >/dev/console
  sleep 5
done
EOF
cat > "$WORK/root/bin/mrr-serial-shell" <<'EOF'
#!/bin/sh
echo "MRR-W29 USB diagnostic shell; logs are in /run (RAM)"
uname -a
cat /run/watchdog.txt 2>/dev/null
export PS1='MRR-W29# '
exec /bin/sh -i
EOF
chmod 0755 "$WORK/root/bin/mrr-serial-shell"
cp "$ROOT/scripts/initramfs-save-diag.sh" "$WORK/root/bin/mrr-save-diag"
cp "$ROOT/scripts/initramfs-start-touch.sh" "$WORK/root/bin/mrr-start-touch"
chmod 0755 "$WORK/root/bin/mrr-start-touch"
mkdir -p "$WORK/root/lib/modules"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/diag-loop.c" -o "$WORK/root/bin/mrr-diag-loop"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/gt7382-read-id.c" -o "$WORK/root/bin/gt7382-read-id"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/touch-display-test.c" -o "$WORK/root/bin/touch-display-test"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/read-key-events.c" -o "$WORK/root/bin/mrr-read-keys"
[[ -s "$OUT/mrr_gt7382.ko" ]] || { echo 'error: build the matching touch module first' >&2; exit 1; }
cp "$OUT/mrr_gt7382.ko" "$WORK/root/lib/modules/"
FIRMWARE_ROOT="${FIRMWARE_ROOT:-$OUT/firmware/qcom/sm8250/huawei/mrr-w29}"
if [[ -d "$FIRMWARE_ROOT" ]]; then
  mkdir -p "$WORK/root/lib/firmware/qcom/sm8250/huawei/mrr-w29"
  # PAS remoteproc requests the MDT and matching B## segments by the DT
  # firmware-name. Include the extracted stock bundles when available.
  for bundle in adsp cdsp slpi venus; do
    [[ -f "$FIRMWARE_ROOT/${bundle}.mdt" ]] && \
      cp -f "$FIRMWARE_ROOT/${bundle}.mdt" \
        "$WORK/root/lib/firmware/qcom/sm8250/huawei/mrr-w29/"
    compgen -G "$FIRMWARE_ROOT/${bundle}.b*" >/dev/null || continue
    cp -f "$FIRMWARE_ROOT/${bundle}.b"* \
      "$WORK/root/lib/firmware/qcom/sm8250/huawei/mrr-w29/"
  done
fi
if [[ -n "${DESKTOP_LAYOUT_FILE:-}" ]]; then
  echo 'error: patch-resident desktop prototype retired; do not build/flash candidate-v14' >&2
  exit 1
fi
FONT="${CONSOLE_FONT:-/usr/share/consolefonts/Lat15-Terminus32x16.psf.gz}"
if [[ -r "$FONT" ]]; then
  mkdir -p "$WORK/root/usr/share/consolefonts"
  gzip -dc "$FONT" > "$WORK/root/usr/share/consolefonts/mrr.psf"
fi
chmod 0755 "$WORK/root/bin/mrr-save-diag"
chmod 0755 "$WORK/root/init"
(cd "$WORK/root" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -9 > "$OUT_INITRD"
echo "initramfs ready: $OUT_INITRD ($(du -h "$OUT_INITRD" | cut -f1))"
