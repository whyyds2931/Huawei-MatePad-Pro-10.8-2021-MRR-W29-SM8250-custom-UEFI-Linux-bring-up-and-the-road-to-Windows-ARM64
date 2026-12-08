#!/bin/sh
# Permanent dual-boot exit from Linux (AutoReturnDxe removed from the UEFI).
#
#   mrr-return-harmonyos            Orderly desktop shutdown, then reboot.
#                                   The UEFI menu shows again and its 15s
#                                   timeout boots HarmonyOS (the default).
#
#   mrr-return-harmonyos --direct   Additionally dd the verified stock boot
#                                   image from the ESP into the boot
#                                   partition, then reboot straight into
#                                   HarmonyOS without the menu. The menu
#                                   stays away until the UEFI boot image is
#                                   re-flashed (fastboot/EDL).
#
#   mrr-return-harmonyos --check-only
#                                   Read-only verification of both exit paths.
set -eu

STOCK_SHA=fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53

usage() {
  echo "usage: $0 [--direct|--check-only]" >&2
  exit 2
}

[ "$#" -le 1 ] || usage
mode=reboot
case "${1:-}" in
  '') ;;
  --direct) mode=direct ;;
  --check-only) mode=check ;;
  *) usage ;;
esac

find_partition() {
  # $1 = GPT PARTNAME, $2 = expected start LBA, $3 = expected 512B sectors.
  for entry in /sys/class/block/*; do
    [ -f "$entry/partition" ] || continue
    grep -qx "PARTNAME=$1" "$entry/uevent" || continue
    [ "$(cat "$entry/start")" = "$2" ] || continue
    [ "$(cat "$entry/size")" = "$3" ] || continue
    dev="/dev/$(basename "$entry")"
    [ -b "$dev" ] || continue
    printf '%s' "$dev"
    return 0
  done
  return 1
}

boot=$(find_partition boot 538672 196608) || { echo 'boot partition not identified' >&2; exit 1; }
patch=$(find_partition patch 1511424 524288) || { echo 'patch partition not identified' >&2; exit 1; }

if [ "$mode" != check ]; then
  test -f /run/mrr-desktop.loop
  helpers=/bin
  [ -x "$helpers/mrr-stop-desktop" ] || helpers=/run
  if [ -x "$helpers/mrr-desktop-time" ]; then "$helpers/mrr-desktop-time" save || true; fi
  "$helpers/mrr-stop-desktop" /run/mrr-desktop-image
  "$helpers/mrr-unmount-desktop"
fi

if [ "$mode" = reboot ]; then
  sync
  reboot -f
fi

# direct/check: read the stock image through the bounded loop helper.
mp=/run/mrr-esp
mkdir -p "$mp"
grep -q " $mp " /proc/mounts && exit 1
loopdev=$(/bin/mrr-diag-loop "$patch") || exit 1
cleanup() {
  if grep -q " $mp " /proc/mounts; then
    umount "$mp" || return 1
  fi
  losetup -d "$loopdev"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mount -t vfat -o ro,nodev,nosuid,noexec "$loopdev" "$mp" || exit 1
[ -f "$mp/stockboot.img" ] || { echo 'stockboot.img missing from ESP' >&2; exit 1; }
[ "$(sha256sum "$mp/stockboot.img" | cut -d' ' -f1)" = "$STOCK_SHA" ] || {
  echo 'stockboot.img hash mismatch' >&2; exit 1;
}

if [ "$mode" = check ]; then
  umount "$mp"
  losetup -d "$loopdev"
  trap - EXIT
  echo "permanent return paths verified: boot=$boot patch=$patch"
  exit 0
fi

# direct: write the verified stock image into the boot partition and
# read the result back for a full hash comparison before rebooting.
echo "writing stock boot to $boot ..."
dd if="$mp/stockboot.img" of="$boot" bs=4M
sync
[ "$(sha256sum "$boot" | cut -d' ' -f1)" = "$STOCK_SHA" ] || {
  echo 'boot partition writeback verification failed' >&2; exit 1;
}
umount "$mp"
losetup -d "$loopdev"
trap - EXIT
reboot -f
