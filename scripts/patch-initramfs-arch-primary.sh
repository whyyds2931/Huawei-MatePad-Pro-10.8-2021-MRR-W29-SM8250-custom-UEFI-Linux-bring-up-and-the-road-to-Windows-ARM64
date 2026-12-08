#!/usr/bin/env bash
# Patch the arch-v4 initramfs so Arch becomes the primary boot target.
#
# Why this exists
# ---------------
# The arch-v4 recovery image booted Arch only when
# /data/mrr-linux/arch-boot.cfg contained ARCH_BOOT=enabled.  That gate file
# lives on the Huawei userdata F2FS container, and writes made to it from the
# diagnostic shell do not survive a reboot: mrr-mount-arch's writer module
# loads with enable_userdata_write=1, but a normal `mount -t mrr_f2fs_userdata`
# from the shell (the only path left once the module is already loaded, since
# rmmod fails with EBUSY) never sets CP_UMOUNT_FLAG, so the next boot replays an
# older checkpoint and the gate reverts to its previous content.
#
# arch-v6 therefore stops consulting the gate: mrr-start-arch always tries the
# Arch handoff.  A failed pre-check still falls through to the diagnostic
# shell, so the device cannot get stuck in a boot loop and the recovery shell
# stays available.
#
# Usage: scripts/patch-initramfs-arch-primary.sh <input.img> <output.img>
set -euo pipefail

IN=${1:?input ramdisk}
OUT=${2:?output ramdisk}
WORK=$(mktemp -d "${TMPDIR:-/tmp}/mrr-irpatch.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

gzip -dc "$IN" | ( cd "$WORK" && cpio -idm --quiet --no-absolute-filenames )

python3 - "$WORK/bin/mrr-start-arch" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
start = s.index('# --- 3. boot gate')
end = s.index('# --- 4. verify the switch would succeed')
new = (
    '# --- 3. boot gate -------------------------------------------------------\n'
    '# arch-v6: this device boots Arch as the primary system.  The historical\n'
    '# ARCH_BOOT gate is no longer consulted because writes to the f2fs\n'
    '# userdata container are not checkpointed reliably enough to keep it set.\n'
    '# A failed switch still lands in the diagnostic shell, so nothing can trap\n'
    '# the device in a boot loop.\n'
    'log "arch boot: primary system (gate ignored in arch-v6)"\n'
    '\n'
)
open(p, 'w').write(s[:start] + new + s[end:])
PY

grep -q 'gate ignored in arch-v6' "$WORK/bin/mrr-start-arch" || {
    echo "error: patch did not apply" >&2
    exit 1
}

( cd "$WORK" && find . -print0 | cpio --null -o -H newc --quiet | gzip -n -9 ) > "$OUT"
ls -l "$OUT"
