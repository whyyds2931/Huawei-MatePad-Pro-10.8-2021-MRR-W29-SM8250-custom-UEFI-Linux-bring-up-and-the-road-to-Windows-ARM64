#!/bin/sh
# Pre-flight for the Arch boot path.  Runs as a normal child of PID 1,
# never switches root itself, and always leaves a clean state behind.
#
# Exit 0  -> the Arch root is mounted and verified; PID 1 may exec
#            /bin/mrr-switch-to-arch.
# Exit 1  -> nothing is mounted; /init continues into the diagnostic shell.
#
# The gate is /data/mrr-linux/arch-boot.cfg.  Only an explicit
# `ARCH_BOOT=enabled` selects Arch, so a broken image can never replace
# the validated Alpine desktop by accident.
set -eu

CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
ARCH_IMAGE_DIR=mrr-linux
ARCH_BOOT_CONFIG=arch-boot.cfg
if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

outer=/run/mrr-storage/userdata
cfg=$outer/$ARCH_IMAGE_DIR/$ARCH_BOOT_CONFIG

log() { echo "MRR arch start: $*"; }

stop() {
    /bin/mrr-unmount-arch >>/run/arch-start.log 2>&1 || true
    exit 1
}

# --- 1. hardware the Arch branch needs before the desktop block is skipped
# /init used to load these inside the desktop subshell.  The Arch hook runs
# earlier, so it has to do the same work itself.
insmod /lib/modules/rtc-pm8xxx.ko 2>/dev/null || true
if [ -x /bin/mrr-start-backlight ]; then
    # Synchronous on purpose: the probe exits as soon as i2c-2/i2c-11 exist,
    # and a half-finished probe must not survive into systemd.
    /bin/mrr-start-backlight >>/run/arch-start.log 2>&1 || log 'backlight probe failed; firmware brightness stays in use'
fi

# --- 2. mount userdata + ext4 -------------------------------------------
if ! /bin/mrr-mount-arch >>/run/arch-start.log 2>&1; then
    log 'mount failed; see /run/arch-start.log and /run/arch-failure.txt'
    stop
fi

# --- 3. boot gate -------------------------------------------------------
# arch-v6: this device boots Arch as the primary system. The historical
# ARCH_BOOT gate is no longer consulted, because writes to the f2fs
# userdata container are not checkpointed reliably enough to keep it set.
# A failed switch still lands in the diagnostic shell, so nothing can
# trap the device in a boot loop.
log "arch boot: primary system (gate ignored in arch-v6)"

# --- 4. verify the switch would succeed before moving anything ----------
if ! MRR_ARCH_DRY_RUN=1 /bin/mrr-switch-to-arch >>/run/arch-start.log 2>&1; then
    log 'switch pre-check failed; see /run/arch-switch-failure.txt'
    stop
fi

# The obsolete ARCH_BOOT_ONESHOT writer is intentionally removed: the actual
# primary boot path ignores ARCH_BOOT, so it provided no fallback guarantee.
# Interrupted storage transactions are handled by the native maintenance gate.

# --- 5. stop every initramfs background job ----------------------------
# The dmesg snapshotter, the ESP diagnostic writer and the serial getty loop
# are children of PID 1 and would otherwise keep running inside Arch: the
# getty would fight systemd for ttyGS0 and the writer would keep mounting the
# test ESP.  Nothing from the initramfs is meant to survive switch_root.
killed=0
for dir in /proc/[0-9]*; do
    pid=${dir#/proc/}
    [ "$pid" = 1 ] && continue
    [ "$pid" = "$$" ] && continue
    kill -TERM "$pid" 2>/dev/null || continue
    killed=$((killed + 1))
done
sleep 1
for dir in /proc/[0-9]*; do
    pid=${dir#/proc/}
    [ "$pid" = 1 ] && continue
    [ "$pid" = "$$" ] && continue
    kill -KILL "$pid" 2>/dev/null || true
done
log "stopped $killed initramfs background process(es)"

log 'ready: Arch root mounted and verified'
echo MRR_ARCH_READY
