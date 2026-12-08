#!/bin/sh
# Switch the running initramfs into the mounted Arch root.
#
# This script MUST run as PID 1 (exec from /init).  It never returns on
# success: switch_root replaces the initramfs with the Arch root and execs
# systemd.  Every check happens before the first mount is moved, so a
# failure leaves the diagnostic shell fully usable.
#
# Set MRR_ARCH_DRY_RUN=1 to run all checks and print the plan without
# touching any mount (used by the offline self-test).
set -eu

root=/run/mrr-arch-root
target=/archroot
dry_run="${MRR_ARCH_DRY_RUN:-0}"

log() { echo "MRR arch switch: $*"; }
fail() {
    echo "$*" > /run/arch-switch-failure.txt
    log "$*"
    exit 1
}

# --- 1. the new root must look like a bootable Arch system --------------
mountpoint -q "$root" || fail "$root is not a mount point; run mrr-mount-arch first"
[ -e /run/mrr-arch.loop ] || fail 'loop device record missing (/run/mrr-arch.loop)'
for d in etc usr proc sys dev run tmp var sbin bin; do
    [ -d "$root/$d" ] || fail "new root is missing /$d"
done
[ -x "$root/sbin/init" ] || fail 'new root has no executable /sbin/init'
[ -x "$root/usr/lib/systemd/systemd" ] ||
    fail 'new root has no /usr/lib/systemd/systemd; this is not a systemd root'

# Refuse to hand PID 1 to something that is not an aarch64 ELF.
magic=$(od -An -tx1 -N4 "$root/sbin/init" 2>/dev/null | tr -d ' \n')
[ "$magic" = "7f454c46" ] || fail "new root /sbin/init is not an ELF binary (magic=$magic)"
[ "$(od -An -tu1 -j18 -N1 "$root/sbin/init" 2>/dev/null | tr -d ' ')" = "183" ] ||
    fail 'new root /sbin/init is not aarch64 (e_machine != 183)'

# Arch Linux ARM ships ID=archarm (plain Arch uses ID=arch).  Match the whole
# line: a prefix match would also accept ID=archfoo from an unrelated image.
grep -qxE 'ID=(arch|archarm)' "$root/etc/os-release" 2>/dev/null ||
    fail 'new root /etc/os-release does not identify Arch Linux'

# A stale read-only or wrong-device ext4 would make systemd unusable.
grep -q " $root " /proc/mounts || fail "$root does not appear in /proc/mounts"

loop=$(cat /run/mrr-arch.loop)
image_desc=$(sed -n "s|^$loop \(.*\) .*|\1|p" /proc/mounts 2>/dev/null || true)

log "new root: $root ($(cat "$root/etc/os-release" 2>/dev/null | sed -n 's/^PRETTY_NAME=//p' | tr -d '\"'))"
log "loop: $loop"

if [ "$dry_run" = 1 ]; then
    log 'dry run: checks passed; would move /dev /proc /sys into the new root and exec switch_root'
    exit 0
fi

# --- 2. keep evidence inside the new root -------------------------------
mkdir -p "$root/var/log"
{
    echo "mrr-arch switch at $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)"
    echo "loop=$loop image=$image_desc"
    cat /proc/cmdline 2>/dev/null
    echo '--- /proc/mounts before switch ---'
    cat /proc/mounts 2>/dev/null
    echo '--- dmesg tail ---'
    dmesg 2>/dev/null | tail -40
} > "$root/var/log/mrr-arch-switch.log" 2>/dev/null || true

# --- 3. move the root mount out of /run so /run can be released ---------
/bin/mrr-prepare-shutdown || fail 'independent shutdown runtime unavailable'
mkdir -p "$target"
mount --move "$root" "$target" || fail "cannot move $root to $target"

relocate() {
    src=$1
    dst=$2
    mountpoint -q "$src" || return 0
    [ -d "$dst" ] || return 0
    mount --move "$src" "$dst" 2>/dev/null && return 0
    # A child mount makes the move fail (EBUSY).  Dropping it is safe:
    # systemd mounts its own /dev, /proc and /sys instances at boot.
    umount -l "$src" 2>/dev/null || true
    log "could not move $src; released it for systemd to mount"
}

# debugfs lives below /sys, so it has to leave first.
relocate /sys/kernel/debug "$target/sys/kernel/debug"
relocate /sys/kernel/security "$target/sys/kernel/security"
relocate /dev/pts "$target/dev/pts"
relocate /dev/shm "$target/dev/shm"
relocate /dev "$target/dev"
relocate /proc "$target/proc"
relocate /sys "$target/sys"

# --- 4. preserve /run and its backing-filesystem child mount ------------
# The old lazy-unmount hid userdata while loop0 retained its superblock. Keep
# it reachable for capacity accounting and the independent shutdown handler.
mount --move /run "$target/run" || fail 'cannot transfer storage/runtime mounts'
mountpoint -q "$target/run/mrr-storage/userdata" || fail 'userdata lost during handoff'

# --- 5. hand PID 1 to systemd ------------------------------------------
log "exec switch_root $target /sbin/init"
if [ -x /bin/busybox ]; then
    exec /bin/busybox switch_root "$target" /sbin/init
fi
exec switch_root "$target" /sbin/init
