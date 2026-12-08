#!/usr/bin/env bash
# Offline systemd verification for the Arch image.
#
# Runs the image's own systemd-analyze against the extracted rootfs with
# qemu-user, so unit syntax and dependency resolution are checked without a
# device.  Two qemu-user limitations are filtered out (they are false
# positives, not image defects):
#   * "Failed to acquire PID reference"      — no real /proc in this context
#   * "Command ... is not executable"        — binfmt exec proxy
#
#   scripts/verify-arch-units.sh [rootfs-dir]
set -uo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TREE="${1:-${ARCH_WORK:-$HOME/mrr-arch-build}/root-base}"
AN="$TREE/usr/bin/systemd-analyze"

[ -x "$AN" ] || { echo "error: no systemd-analyze in $TREE" >&2; exit 1; }
command -v qemu-aarch64-static >/dev/null || { echo 'error: qemu-aarch64-static required' >&2; exit 1; }

echo "# systemd unit verification"
echo "  rootfs: $TREE"
echo "  systemd: $(qemu-aarch64-static -L "$TREE" "$TREE/usr/bin/systemctl" --version 2>/dev/null | head -1)"

fail=0
for unit in multi-user.target graphical.target \
            sshd.service NetworkManager.service \
            systemd-journald.service systemd-timesyncd.service fstrim.timer \
            dbus.service polkit.service sddm.service; do
    if [ ! -e "$TREE/usr/lib/systemd/system/$unit" ]; then
        echo "  skip  $unit (not installed)"
        continue
    fi
    out=$(qemu-aarch64-static -L "$TREE" "$AN" --root="$TREE" --man=no verify "$unit" 2>&1 |
          grep -v 'Failed to acquire PID reference' |
          grep -v 'is not executable: Invalid argument' |
          grep -v "Can't show .*(.*), man may not be installed" |
          grep -vE "^\s*$")
    if [ -z "$out" ]; then
        echo "  OK    $unit"
    else
        echo "  WARN  $unit"
        printf '%s\n' "$out" | sed 's/^/          /' | head -15
        fail=$((fail + 1))
    fi
done

echo '# enabled units'
for l in \
    etc/systemd/system/getty.target.wants/getty@tty1.service \
    etc/systemd/system/multi-user.target.wants/sshd.service \
    etc/systemd/system/multi-user.target.wants/NetworkManager.service \
    etc/systemd/system/timers.target.wants/fstrim.timer ; do
    if [ -L "$TREE/$l" ]; then
        echo "  OK    $l"
    else
        echo "  MISS  $l"
        fail=$((fail + 1))
    fi
done

echo '# desktop boot gate'
# There is no display manager.  SDDM must be masked (see
# docs/sddm-vt-conflict-fix-20261126.md) and the session comes from the tty1
# autologin drop-in plus mrr-start-plasma.
STAGE=$(sed -n 's/^stage=//p' "$TREE/etc/mrr-arch-image" 2>/dev/null | head -1)
if [ "$STAGE" = desktop ]; then
    if [ -L "$TREE/etc/systemd/system/sddm.service" ] &&
       [ "$(readlink "$TREE/etc/systemd/system/sddm.service")" = /dev/null ]; then
        echo '  OK    sddm.service is masked'
    else
        echo '  MISS  sddm.service is not masked to /dev/null'
        fail=$((fail + 1))
    fi
    for f in usr/local/bin/mrr-start-plasma \
             home/mrr/.bash_profile \
             etc/systemd/system/getty@tty1.service.d/autologin.conf; do
        if [ -e "$TREE/$f" ]; then
            echo "  OK    $f"
        else
            echo "  MISS  $f"
            fail=$((fail + 1))
        fi
    done
    if grep -q -- '--autologin mrr' \
            "$TREE/etc/systemd/system/getty@tty1.service.d/autologin.conf" 2>/dev/null; then
        echo '  OK    getty@tty1 autologins mrr'
    else
        echo '  BAD   getty@tty1 does not autologin mrr'
        fail=$((fail + 1))
    fi
fi
if [ -e "$TREE/etc/systemd/system/multi-user.target.wants/sddm.service" ]; then
    echo '  BAD   sddm is pulled in by multi-user.target'
    fail=$((fail + 1))
fi
if [ -L "$TREE/etc/systemd/system/default.target" ]; then
    printf '  default target -> %s\n' "$(readlink "$TREE/etc/systemd/system/default.target")"
fi


echo "# masked units (expected)"
for l in etc/systemd/system/systemd-oomd.service etc/systemd/system/systemd-firstboot.service; do
    [ -L "$TREE/$l" ] && echo "  OK    $l -> $(readlink "$TREE/$l")" || echo "  MISS  $l"
done

echo
[ "$fail" = 0 ] && echo 'RESULT: PASS' || echo "RESULT: $fail warning(s) — review above"
exit 0
