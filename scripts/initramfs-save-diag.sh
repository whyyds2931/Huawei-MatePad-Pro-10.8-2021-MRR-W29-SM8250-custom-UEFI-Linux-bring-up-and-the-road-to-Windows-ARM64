#!/bin/sh
# Write diagnostics only to this project's identified patch ESP (v3 permanent
# layout: 160 MiB FAT carrying stockboot.img). Never format a partition or
# mount userdata/system. --check-image is read-only.
set -eu

check_image() {
  [ "$(dd if="$1" bs=1 skip=71 count=11 2>/dev/null)" = 'MRR_ESP    ' ] || return 1
  [ "$(dd if="$1" bs=1 skip=82 count=8 2>/dev/null)" = 'FAT32   ' ] || return 1
  [ "$(od -An -tu2 -j11 -N2 "$1" | tr -d ' \n')" = 512 ] || return 1
  [ "$(od -An -tu2 -j19 -N2 "$1" | tr -d ' \n')" = 0 ] || return 1
  # BPB 32-bit total sector count: 327680 sectors = 160 MiB v3 ESP.
  [ "$(od -An -tu4 -j32 -N4 "$1" | tr -d ' \n')" = 327680 ] || return 1
}

if [ "${1:-}" = --check-image ] && [ "$#" -eq 2 ]; then
  check_image "$2"
  exit
fi
[ "$#" -eq 0 ] || exit 2

selected=
matches=0
for entry in /sys/class/block/*; do
  [ -f "$entry/partition" ] || continue
  grep -qx 'PARTNAME=patch' "$entry/uevent" || continue
  # Linux sysfs start/size use 512-byte sectors, including on 4K UFS.
  [ "$(cat "$entry/start")" = 1511424 ] || continue
  [ "$(cat "$entry/size")" = 524288 ] || continue
  dev="/dev/$(basename "$entry")"
  [ -b "$dev" ] || continue
  check_image "$dev" || continue
  selected=$dev
  matches=$((matches + 1))
done
[ "$matches" -eq 1 ] || exit 1

mp=/run/mrr-esp
mkdir -p "$mp"
grep -q " $mp " /proc/mounts && exit 1
loopdev=$(/bin/mrr-diag-loop "$selected") || exit 1
cleanup() {
  if grep -q " $mp " /proc/mounts; then
    umount "$mp" || return 1
  fi
  losetup -d "$loopdev"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount -t vfat -o rw,nodev,nosuid,noexec,noatime "$loopdev" "$mp" || exit 1
# v3 permanent ESP must carry the verified stock image; its absence means
# this is not our permanent patch partition.
[ -f "$mp/stockboot.img" ] || exit 1
[ "$(sha256sum "$mp/stockboot.img" | cut -d' ' -f1)" = \
  'fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53' ] || exit 1
{
  echo 'MRR-W29 runtime diagnostic snapshot'
  printf 'partition: %s\nuptime: ' "$selected"
  cat /proc/uptime
  uname -a
  cat /proc/cmdline
  echo '--- watchdog ---'
  cat /run/watchdog.txt 2>/dev/null || true
  echo '--- deferred devices ---'
  cat /sys/kernel/debug/devices_deferred 2>/dev/null || true
  echo '--- UDC / framebuffer ---'
  ls -l /sys/class/udc /sys/class/graphics 2>/dev/null || true
  for state in /sys/class/udc/*/state /sys/class/graphics/fb*/name; do
    [ -r "$state" ] || continue
    printf '%s: ' "$state"
    cat "$state"
  done
  echo '--- USB controller register dumps ---'
  for dump in /sys/kernel/debug/usb/*/regdump /sys/kernel/debug/*dwc*/regdump; do
    [ -r "$dump" ] || continue
    echo "$dump"
    head -c 65536 "$dump"
  done
  echo '--- dmesg (last 1.5 MiB) ---'
  dmesg | tail -c 1572864
} > "$mp/linux-diagnostic.tmp"
mv "$mp/linux-diagnostic.tmp" "$mp/linux-diagnostic.txt"
cat /proc/uptime >> "$mp/linux-uptime.txt"
sync
umount "$mp"
losetup -d "$loopdev"
trap - EXIT
printf 'MRR diagnostic saved; uptime: '
cat /proc/uptime
