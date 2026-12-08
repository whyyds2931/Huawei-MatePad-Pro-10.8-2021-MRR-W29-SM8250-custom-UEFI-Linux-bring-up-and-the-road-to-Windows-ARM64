#!/bin/sh
# Flip the Arch boot gate from the initramfs diagnostic shell:
#
#   mrr-arch-boot status          # what would happen on the next boot
#   mrr-arch-boot enable          # boot Arch next time
#   mrr-arch-boot enable-oneshot  # boot Arch once, then return to this shell
#   mrr-arch-boot disable         # stay on the Alpine/Xfce desktop
#
# The gate lives in Huawei userdata, so no reflash and no host tools are
# needed.  Maintenance mode is used: only the F2FS container is mounted, the
# Arch image itself is never opened, so this works even when that image is
# broken (which is exactly when the gate has to be turned off again).
set -eu

CONFIG="${MRR_ARCH_CONFIG:-/etc/arch-image.conf}"
ARCH_IMAGE_DIR=mrr-linux
ARCH_IMAGE_NAME=arch-root.img
ARCH_BOOT_CONFIG=arch-boot.cfg
if [ -r "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
fi

outer=/run/android-data-rw
cfg=$outer/$ARCH_IMAGE_DIR/$ARCH_BOOT_CONFIG
action="${1:-status}"

fail() { echo "mrr-arch-boot: $*" >&2; exit 1; }

if mountpoint -q "$outer"; then
    fail "$outer is already mounted (a desktop session is running); stop it first"
fi

MRR_ARCH_USERDATA_ONLY=1 /bin/mrr-mount-arch >/run/arch-boot-toggle.log 2>&1 ||
    { cat /run/arch-boot-toggle.log >&2; fail 'cannot mount userdata'; }

current=disabled
if [ -f "$cfg" ]; then
    current=$(sed -n 's/^ARCH_BOOT=//p' "$cfg" | tail -1)
fi

case "$action" in
    status)
        echo "arch boot gate: ${current:-disabled}"
        if [ -f "$cfg" ]; then
            oneshot=$(sed -n 's/^ARCH_BOOT_ONESHOT=//p' "$cfg" | tail -1)
            [ "$oneshot" = 1 ] && echo 'mode: one-shot (gate disarms itself before the handoff)'
            echo "--- $cfg ---"
            cat "$cfg"
        fi
        ;;
    enable|enable-oneshot|disable)
        if [ "$action" != disable ]; then
            [ -f "$outer/$ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME" ] ||
                fail "$ARCH_IMAGE_DIR/$ARCH_IMAGE_NAME is missing; install the image first"
            mkdir -p "$(dirname "$cfg")"
            {
                echo "# Written by mrr-arch-boot on $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)"
                echo '# ARCH_BOOT=enabled makes the initramfs switch_root into the Arch image.'
                echo 'ARCH_BOOT=enabled'
                if [ "$action" = enable-oneshot ]; then
                    echo '# Disarmed by mrr-start-arch just before the handoff: a failed'
                    echo '# switch_root therefore cannot trap the device in a boot loop.'
                    echo 'ARCH_BOOT_ONESHOT=1'
                fi
            } > "$cfg"
        else
            mkdir -p "$(dirname "$cfg")"
            cat > "$cfg" <<EOF
# Written by mrr-arch-boot on $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)
ARCH_BOOT=disabled
EOF
        fi
        sync
        echo "arch boot gate set to: $action"
        ;;
    *)
        echo 'usage: mrr-arch-boot {status|enable|enable-oneshot|disable}' >&2
        exit 2
        ;;
esac

/bin/mrr-unmount-arch >>/run/arch-boot-toggle.log 2>&1 || echo 'warning: cleanup incomplete; see /run/arch-boot-toggle.log' >&2
