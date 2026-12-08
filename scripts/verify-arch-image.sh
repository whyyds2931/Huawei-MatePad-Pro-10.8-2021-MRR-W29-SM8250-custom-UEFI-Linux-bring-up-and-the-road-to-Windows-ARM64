#!/usr/bin/env bash
# Verify an Arch image offline: no mount, no root, no device access.
#
#   scripts/verify-arch-image.sh out/arch-v1/arch-root.img [--report FILE]
#
# Checks the ext4 superblock, the filesystem itself (e2fsck -fn) and the
# contents that determine whether the image can boot under systemd:
#   /sbin/init symlink -> systemd, multi-user target, sshd/NM/service links,
#   the MRR marker, an empty machine-id, and an fstab without a root entry.
set -euo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF="${MRR_ARCH_CONFIG:-$ROOT/config/arch-image.conf}"
# shellcheck disable=SC1090
[ -r "$CONF" ] && . "$CONF"

IMG="${1:-$ROOT/out/arch-v1/arch-root.img}"
shift || true
REPORT=""
while [ $# -gt 0 ]; do
    case "$1" in
        --report) REPORT=$2; shift 2 ;;
        *) echo "unknown argument: $1" >&2; exit 2 ;;
    esac
done
[ -f "$IMG" ] || { echo "error: image not found: $IMG" >&2; exit 1; }
[ ! -L "$IMG" ] || { echo "error: image is a symlink" >&2; exit 1; }

MARKER="${ARCH_IMAGE_MARKER:-MRR_ARCH_IMAGE_V1}"
UUID_EXPECTED="${ARCH_FS_UUID:-}"
LABEL_EXPECTED="${ARCH_FS_LABEL:-ARCHROOT}"
FAIL=0
OUT=$(mktemp)
trap 'rm -f "$OUT"' EXIT

pass() { printf '  PASS  %s\n' "$*" | tee -a "$OUT"; }
fail() { printf '  FAIL  %s\n' "$*" | tee -a "$OUT"; FAIL=1; }
info() { printf '  ..    %s\n' "$*" | tee -a "$OUT"; }

echo "== image: $IMG"
echo "   size: $(stat -c %s "$IMG") bytes ($(du -h --apparent-size "$IMG" | cut -f1) apparent, $(du -h "$IMG" | cut -f1) allocated)"

echo '== superblock'
read_sb() { dumpe2fs -h "$IMG" 2>/dev/null | sed -n "s/^$1:[[:space:]]*//p" | head -1; }
FS_UUID=$(read_sb 'Filesystem UUID')
FS_LABEL=$(read_sb 'Filesystem volume name')
STATE=$(read_sb 'Filesystem state')
BLOCKS=$(read_sb 'Block count')
BSIZE=$(read_sb 'Block size')
FREE=$(read_sb 'Free blocks')
info "uuid=$FS_UUID label=$FS_LABEL state=$STATE"
info "blocks=$BLOCKS block_size=$BSIZE free=$FREE"
[ -n "$BLOCKS" ] || { echo 'cannot read ext4 superblock' >&2; exit 1; }

[ -z "$UUID_EXPECTED" ] || { [ "$FS_UUID" = "$UUID_EXPECTED" ] && pass "uuid matches $UUID_EXPECTED" || fail "uuid $FS_UUID != $UUID_EXPECTED"; }
[ "$FS_LABEL" = "$LABEL_EXPECTED" ] && pass "label is $LABEL_EXPECTED" || fail "label '$FS_LABEL' != '$LABEL_EXPECTED'"
[ "$STATE" = clean ] && pass 'filesystem state is clean' || fail "filesystem state is '$STATE'"
[ "$BSIZE" = 4096 ] && pass 'block size 4096' || info "block size $BSIZE (not fatal)"

echo '== e2fsck -fn (read-only)'
if e2fsck -fn "$IMG" >/tmp/fsck.$$ 2>&1; then
    pass 'e2fsck -fn clean'
else
    fail 'e2fsck -fn reports problems'
    sed -n '1,20p' /tmp/fsck.$$ | sed 's/^/        /'
fi
rm -f /tmp/fsck.$$

echo '== contents'
has() { # path [expected-readlink-target]
    if debugfs -R "stat $1" "$IMG" 2>/dev/null | grep -q '^Inode:'; then
        pass "$1"
    else
        fail "$1 missing"
    fi
}
has_empty() {
    body=$(debugfs -R "cat $1" "$IMG" 2>/dev/null | head -1)
    [ -z "$body" ] && pass "$1 is empty (first boot will initialise it)" || fail "$1 is not empty: '$body'"
}
has_not() {
    if debugfs -R "stat $1" "$IMG" 2>/dev/null | grep -q '^Inode:'; then
        fail "$1 must not exist in the image"
    else
        pass "$1 correctly absent"
    fi
}

has /usr/lib/systemd/systemd
has /sbin/init
has /etc/os-release
has /etc/fstab
has /etc/hostname
has /etc/mrr-arch-image
has /etc/udev/rules.d/70-mrr-console.rules
has /etc/NetworkManager/conf.d/10-mrr.conf
has /etc/systemd/journald.conf.d/10-mrr.conf
has /usr/lib/systemd/system/multi-user.target
has /usr/lib/systemd/system/NetworkManager.service
has /usr/lib/systemd/system/sshd.service
has /usr/bin/pacman
has /home/mrr
has /etc/systemd/system/getty.target.wants/getty@tty1.service
has /etc/systemd/system/multi-user.target.wants/NetworkManager.service
has /etc/systemd/system/multi-user.target.wants/sshd.service
has /usr/lib/modules/7.2.0+/modules.dep

echo '== marker and first-boot state'
mk=$(debugfs -R "cat /etc/mrr-arch-image" "$IMG" 2>/dev/null | head -1)
[ "$mk" = "$MARKER" ] && pass "marker=$MARKER" || fail "marker '$mk' != '$MARKER'"
has_empty /etc/machine-id
has_not /etc/ssh/ssh_host_ed25519_key

echo '== no foreign kernel payload'
# A second kernel tree or a populated /boot means the distribution kernel came
# back through an upgrade; both waste hundreds of MiB and confuse modprobe.
has_not /boot/Image
# debugfs -p prints /inode/mode/uid/gid/name/
trees=$(debugfs -R "ls -p /usr/lib/modules" "$IMG" 2>/dev/null |
        awk -F/ 'NF>5 {print $6}' | grep -vE '^(|\.|\.\.)$' | sort)
info "module trees: $(printf '%s ' $trees)"
if printf '%s' "$trees" | grep -q '^7\.2\.0-g9814fb2a88ea-dirty$'; then
    pass 'module tree for the boot release (7.2.0-g9814fb2a88ea-dirty)'
else
    fail "missing the boot-release module tree; modprobe would find nothing: $(printf '%s ' $trees)"
fi
if printf '%s' "$trees" | grep -qE 'g71f4068'; then
    fail 'image contains modules built for 7.2.0-g71f4068 (never loads, masks real gaps)'
else
    pass 'no modules for a foreign kernel release'
fi

echo '== fstab must not describe the root filesystem'
if debugfs -R "cat /etc/fstab" "$IMG" 2>/dev/null | grep -qvE '^\s*(#|$)'; then
    if debugfs -R "cat /etc/fstab" "$IMG" 2>/dev/null | grep -vE '^\s*(#|$)' | grep -qE '[[:space:]]/[[:space:]]'; then
        fail 'fstab contains a root (/) entry'
    else
        pass 'fstab has no / entry'
    fi
else
    info 'fstab is empty'
fi

echo '== desktop stage (only when the image records stage=desktop)'
STAGE_REC=$(debugfs -R "cat /etc/mrr-arch-image" "$IMG" 2>/dev/null | sed -n 's/^stage=//p' | head -1)
info "stage: ${STAGE_REC:-base}"
if [ "$STAGE_REC" = desktop ]; then
    has /etc/xdg/weston/weston.ini
    has /etc/sddm.conf.d/10-mrr.conf
    has /etc/profile.d/mrr-wayland.sh
    has /usr/local/bin/mrr-gpu-check
    has /usr/local/bin/mrr-weston
    has /usr/local/bin/mrr-desktop-mode
    has /usr/lib/systemd/system/sddm.service
    # No display manager: the session is the tty1 autologin.  SDDM stays
    # installed but masked, because its SeatManager can start a second greeter
    # on the VT the autologin session owns (docs/sddm-vt-conflict-fix-20261126.md).
    has /usr/local/bin/mrr-start-plasma
    has /home/mrr/.bash_profile
    has /etc/systemd/system/getty@tty1.service.d/autologin.conf
    # Power policy: Plasma 6 reads powerdevilrc, and the stock profile suspends
    # after 10 min, which removes the USB gadget serial with it.  Assert both
    # the policy file and the sleep-target masks so an offline re-deploy cannot
    # silently drop either half (docs/power-suspend-serial-fix-20261126.md).
    has /home/mrr/.config/powerdevilrc
    if debugfs -R "cat /home/mrr/.config/powerdevilrc" "$IMG" 2>/dev/null |
            grep -q '^AutoSuspendIdleTimeoutSec=0$'; then
        pass 'powerdevilrc disables auto suspend'
    else
        fail 'powerdevilrc would auto-suspend and drop the serial console'
    fi
    has /etc/systemd/logind.conf.d/99-mrr.conf
    for t in sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target; do
        if debugfs -R "stat /etc/systemd/system/$t" "$IMG" 2>/dev/null |
                grep -q '/dev/null'; then
            pass "$t is masked"
        else
            fail "$t is not masked"
        fi
    done
    has /etc/xdg/kscreenlockerrc
    if debugfs -R "cat /etc/xdg/kscreenlockerrc" "$IMG" 2>/dev/null |
            grep -q '^Autolock=false$'; then
        pass 'system-wide lock default keeps autolock off'
    else
        fail 'system-wide kscreenlockerrc would enable autolock'
    fi
    if debugfs -R "cat /home/mrr/.config/kscreenlockerrc" "$IMG" 2>/dev/null |
            grep -q '^Autolock=false$'; then
        pass 'kscreenlockerrc keeps autolock off until the OSK is proven'
    else
        fail 'kscreenlockerrc enables autolock (lock-out risk without OSK)'
    fi
    has /usr/bin/weston
    has /usr/bin/kwin_wayland
    has /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/a650_zap.mdt
    has /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/a650_zap.b00
    has /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/a650_zap.b01
    has /usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/a650_zap.b02
    if debugfs -R "stat /etc/systemd/system/sddm.service" "$IMG" 2>/dev/null |
            grep -q '/dev/null'; then
        pass 'sddm.service is masked'
    else
        fail 'sddm.service is not masked (it must not be started)'
    fi
    # The compositor must not own the boot by default: simpledrm scanout is
    # still unvalidated, and multi-user keeps the serial console reachable.
    if debugfs -R "stat /etc/systemd/system/default.target" "$IMG" 2>/dev/null |
            grep -q 'multi-user.target'; then
        pass 'default target is multi-user.target (graphical is opt-in)'
    else
        fail 'default target is not multi-user.target'
    fi
    if debugfs -R "stat /etc/systemd/system/multi-user.target.wants/sddm.service" "$IMG" 2>/dev/null |
            grep -q '^Inode:'; then
        fail 'sddm.service is wanted by multi-user.target; it must only run under graphical.target'
    else
        pass 'sddm.service is not pulled in by multi-user.target'
    fi
    # --- tuned session defaults (baked 2026-11-27) -------------------------
    # These existed only on the device until they were captured here; a reflash
    # used to revert brightness handling, the touchscreen driver and the whole
    # theming/layout, which looked like a regression in the image build.
    has /etc/udev/rules.d/99-mrr-backlight.rules
    if debugfs -R "cat /etc/udev/rules.d/99-mrr-backlight.rules" "$IMG" 2>/dev/null |
            grep -q 'SUBSYSTEM=="backlight"'; then
        pass 'backlight udev rule matches any backlight node'
    else
        fail 'backlight udev rule targets a node name that no longer exists'
    fi
    has /etc/systemd/system/mrr-backlight-perms.service
    has /etc/systemd/system/multi-user.target.wants/mrr-backlight-perms.service
    has /usr/local/libexec/mrr-load-touch
    has /etc/systemd/system/mrr-touch.service
    has /etc/systemd/system/multi-user.target.wants/mrr-touch.service
    # The build namespace cannot create uid-1001 files, so the image ships a
    # root-owned /home/mrr and this unit fixes it before the session starts.
    # Without it the autologin session dies on chdir() EACCES.
    has /etc/systemd/system/mrr-ownership.service
    has /etc/systemd/system/multi-user.target.wants/mrr-ownership.service
    if debugfs -R "cat /etc/systemd/system/mrr-ownership.service" "$IMG" 2>/dev/null |
            grep -q 'Before=systemd-user-sessions.service'; then
        pass 'ownership fix runs before the user session starts'
    else
        fail 'ownership fix is not ordered before the session'
    fi
    has /usr/lib/modules/7.2.0-g9814fb2a88ea-dirty/kernel/drivers/input/touchscreen/mrr_gt7382.ko
    has_not /etc/systemd/system/mrr-gpu-tuning.service
    has /home/mrr/.config/kdeglobals
    if debugfs -R "cat /home/mrr/.config/kdeglobals" "$IMG" 2>/dev/null |
            grep -q '^widgetStyle=Darkly$'; then
        pass 'kdeglobals selects the Darkly widget style'
    else
        fail 'kdeglobals does not select Darkly (package style mismatch)'
    fi
    if debugfs -R "cat /home/mrr/.config/kdeglobals" "$IMG" 2>/dev/null |
            grep -q '^Theme=Papirus-Dark$'; then
        pass 'kdeglobals selects the Papirus-Dark icon theme'
    else
        fail 'icon theme is not Papirus-Dark'
    fi
    has /home/mrr/.config/plasmarc
    if debugfs -R "cat /home/mrr/.config/plasmarc" "$IMG" 2>/dev/null |
            grep -q '^name=Ant-Dark$'; then
        pass 'plasmarc selects the translucent Ant-Dark theme'
    else
        fail 'plasmarc does not select Ant-Dark (panel blur has nothing to render)'
    fi
    has /home/mrr/.config/plasmashellrc
    if debugfs -R "cat /home/mrr/.config/plasmashellrc" "$IMG" 2>/dev/null |
            grep -q '^panelOpacity=2$'; then
        pass 'panels use the translucent background variant'
    else
        fail 'panelOpacity is not 2 (panels render solid)'
    fi
    has /home/mrr/.config/plasma-org.kde.plasma.desktop-appletsrc
    has /home/mrr/.local/share/plasma/desktoptheme/Ant-Dark/metadata.desktop
    has /home/mrr/.local/share/color-schemes/LichDark.colors
    has /home/mrr/.local/share/konsole/LichDark.profile
    has /home/mrr/Pictures/shibuya.jpg
    has /usr/lib/qt6/plugins/styles/darkly6.so
else
    info 'base image: no desktop assertions'
fi

echo '== summary'
if [ "$FAIL" = 0 ]; then
    echo '  RESULT: PASS'
else
    echo '  RESULT: FAIL'
fi

if [ -n "$REPORT" ]; then
    {
        echo "# Arch image verification"
        echo "image: $IMG"
        echo "time: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        echo "uuid: $FS_UUID"
        echo "label: $FS_LABEL"
        echo "blocks: $BLOCKS free: $FREE block_size: $BSIZE"
        echo "result: $([ "$FAIL" = 0 ] && echo PASS || echo FAIL)"
        echo
        cat "$OUT"
    } > "$REPORT"
    echo "  report: $REPORT"
fi

exit "$FAIL"
