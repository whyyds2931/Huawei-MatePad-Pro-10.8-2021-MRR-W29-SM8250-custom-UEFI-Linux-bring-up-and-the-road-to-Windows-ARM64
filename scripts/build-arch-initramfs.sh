#!/usr/bin/env bash
# Add the Arch Linux ARM boot branch to an existing, validated initramfs.
#
# Additive only: the existing /init body (Alpine desktop + diagnostic shell)
# stays byte-for-byte identical, and the new branch is skipped unless
# /data/mrr-linux/arch-boot.cfg contains ARCH_BOOT=enabled.  The result is a
# normal gzip cpio archive, so pack-esp.sh / pack_patch.py keep working.
#
# Usage:
#   scripts/build-arch-initramfs.sh [base-initramfs.img]
set -euo pipefail

# A busybox multicall directory in the caller's PATH shadows GNU tools; pin a
# deterministic system PATH (see scripts/build-arch-rootfs.sh).
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE_INITRD="${1:-$ROOT/out/stable-v2-drivers/initramfs-stable-v2.img}"
ARCH_OUT="${ARCH_OUT:-$ROOT/out/arch-v1}"
ARCH_WORK="${ARCH_WORK:-$HOME/mrr-arch-build}"
OUT_NAME="${ARCH_INITRAMFS_NAME:-initramfs-arch-v1.img}"

# ARCH_KERNEL_RELEASE / ARCH_MODULE_DIR may come from the environment or from
# config/arch-image.conf; both control the module-pairing gate below.  The
# environment wins, so a one-off build can target a specific kernel without
# editing the shared config.
_env_release="${ARCH_KERNEL_RELEASE:-}"
_env_module_dir="${ARCH_MODULE_DIR:-}"
_env_overlay="${ARCH_OVERLAY_DIR:-}"
if [ -r "$ROOT/config/arch-image.conf" ]; then
    # shellcheck disable=SC1090
    . "$ROOT/config/arch-image.conf"
fi
ARCH_KERNEL_RELEASE="${_env_release:-${ARCH_KERNEL_RELEASE:-}}"
ARCH_MODULE_DIR="${_env_module_dir:-${ARCH_MODULE_DIR:-}}"
# Optional directory tree copied over the unpacked initramfs root.  The base
# payload is a released artifact, so fixes that live in the repository (for
# example the touchscreen node re-resolution in mrr-start-desktop) reach the
# device by being overlaid here instead of by rebuilding the whole ramdisk.
ARCH_OVERLAY_DIR="${_env_overlay:-${ARCH_OVERLAY_DIR:-}}"

# ---------------------------------------------------------------------------
# Outer stage
# ---------------------------------------------------------------------------
if [ "${MRR_ARCH_IN_NS:-0}" != 1 ]; then
    [ -f "$BASE_INITRD" ] || { echo "error: base initramfs not found: $BASE_INITRD" >&2; exit 1; }
    mkdir -p "$ARCH_OUT" "$ARCH_WORK/stage" "$ARCH_WORK/artifacts"
    # Stage the payload where the sandbox can read it.
    install -m 0644 "$ROOT/config/arch-image.conf"        "$ARCH_WORK/stage/arch-image.conf"
    install -m 0755 "$ROOT/scripts/mount-arch-image.sh"   "$ARCH_WORK/stage/mrr-mount-arch"
    install -m 0755 "$ROOT/scripts/unmount-arch-image.sh" "$ARCH_WORK/stage/mrr-unmount-arch"
    install -m 0755 "$ROOT/scripts/switch-to-arch.sh"     "$ARCH_WORK/stage/mrr-switch-to-arch"
    install -m 0755 "$ROOT/scripts/start-arch.sh"         "$ARCH_WORK/stage/mrr-start-arch"
    install -m 0755 "$ROOT/scripts/install-arch-image.sh" "$ARCH_WORK/stage/mrr-install-arch"
    install -m 0755 "$ROOT/scripts/arch-boot-toggle.sh"   "$ARCH_WORK/stage/mrr-arch-boot"
    cp -f "$BASE_INITRD" "$ARCH_WORK/stage/base-initramfs.img"

    MRR_ARCH_IN_NS=1 ARCH_WORK="$ARCH_WORK" OUT_NAME="$OUT_NAME" \
        ARCH_KERNEL_RELEASE="$ARCH_KERNEL_RELEASE" ARCH_MODULE_DIR="$ARCH_MODULE_DIR" \
        ARCH_OVERLAY_DIR="$ARCH_OVERLAY_DIR" \
        unshare -r --map-root-user --mount --pid --fork --propagation private \
        bash "${BASH_SOURCE[0]}" "$ARCH_WORK/stage/base-initramfs.img"

    install -m 0644 "$ARCH_WORK/artifacts/$OUT_NAME" "$ARCH_OUT/$OUT_NAME"
    ( cd "$ARCH_OUT" && sha256sum "$OUT_NAME" > "$OUT_NAME.sha256" )
    echo '== arch initramfs =='
    ls -la "$ARCH_OUT/$OUT_NAME" "$ARCH_OUT/$OUT_NAME.sha256"
    exit 0
fi

# ---------------------------------------------------------------------------
# Inner stage (namespace root)
# ---------------------------------------------------------------------------
BASE_INITRD="$1"
STAGE="$ARCH_WORK/stage"
TREE="$ARCH_WORK/initramfs-arch"
ART="$ARCH_WORK/artifacts"
mkdir -p "$ART"

say() { printf '\n=== %s ===\n' "$*"; }

say 'unpacking base initramfs'
rm -rf "$TREE"
mkdir -p "$TREE"
( cd "$TREE" && gzip -dc "$BASE_INITRD" | cpio -idmu --quiet )
[ -x "$TREE/bin/busybox" ] || { echo 'error: base initramfs has no busybox' >&2; exit 1; }
[ -f "$TREE/init" ] || { echo 'error: base initramfs has no /init' >&2; exit 1; }

say 'installing the Arch branch'
install -m 0644 "$STAGE/arch-image.conf"   "$TREE/etc/arch-image.conf"
install -m 0755 "$STAGE/mrr-mount-arch"    "$TREE/bin/mrr-mount-arch"
install -m 0755 "$STAGE/mrr-unmount-arch"  "$TREE/bin/mrr-unmount-arch"
install -m 0755 "$STAGE/mrr-switch-to-arch" "$TREE/bin/mrr-switch-to-arch"
install -m 0755 "$STAGE/mrr-start-arch"    "$TREE/bin/mrr-start-arch"
# Device-side tooling: install the image and flip the boot gate from the
# diagnostic shell, without host tools and without reflashing anything.
install -m 0755 "$STAGE/mrr-install-arch"  "$TREE/bin/mrr-install-arch"
install -m 0755 "$STAGE/mrr-arch-boot"     "$TREE/bin/mrr-arch-boot"

if [ -n "${ARCH_OVERLAY_DIR:-}" ]; then
    say "overlaying fixes from $ARCH_OVERLAY_DIR"
    [ -d "$ARCH_OVERLAY_DIR" ] || { echo "error: ARCH_OVERLAY_DIR not a directory: $ARCH_OVERLAY_DIR" >&2; exit 1; }
    ( cd "$ARCH_OVERLAY_DIR" && find . -type f -print0 |
        while IFS= read -r -d '' f; do
            install -D -m "$(stat -c %a "$f")" "$f" "$TREE/$f"
            echo "  overlay $f"
        done )
fi

say 'patching /init (additive hook, original body untouched)'
python3 - "$TREE/init" <<'PY'
from pathlib import Path
import sys

p = Path(sys.argv[1])
s = p.read_text()
# The hook must go BEFORE the desktop subshell: that subshell mounts Huawei
# userdata and launches Xfce, which would collide with the Arch mount.
needle = '(\n  insmod /lib/modules/overlay.ko\n'
assert s.count(needle) == 1, 'init layout changed; refusing to patch'

hook = '''# --- Arch Linux ARM branch ------------------------------------------------
# mrr-start-arch only mounts and verifies: it returns non-zero unless
# /data/mrr-linux/arch-boot.cfg contains ARCH_BOOT=enabled and the image
# passes every check.  Only then does PID 1 hand over to systemd.
if /bin/mrr-start-arch; then
  exec /bin/mrr-switch-to-arch
fi
'''

if '/bin/mrr-start-arch' in s:
    print('hook already present')
else:
    s = s.replace(needle, hook + needle)
    p.write_text(s)
    print('hook installed before the desktop subshell')
PY

say 'kernel module pairing'
# The initramfs inherits its modules from the base payload.  A module built for
# another kernel release loads with "invalid module format" and only at boot,
# which is the worst possible moment to discover a mismatch.  Measured on the
# device: the stable-v2 payload shipped 7.2.0-g71f4068cb254 while the running
# kernel was 7.2.0-g9814fb2a88ea, so userdata could not be mounted at all.
if [ -n "${ARCH_MODULE_DIR:-}" ]; then
    [ -d "$ARCH_MODULE_DIR" ] || { echo "error: ARCH_MODULE_DIR not a directory: $ARCH_MODULE_DIR" >&2; exit 1; }
    for ko in "$ARCH_MODULE_DIR"/*.ko; do
        [ -f "$ko" ] || continue
        install -m 0644 "$ko" "$TREE/lib/modules/$(basename "$ko")"
        echo "  injected $(basename "$ko")"
    done
fi

critical='f2fs_mrr_userdata rtc-pm8xxx mrr_gt7382'
optional='f2fs_mrr_ro mrr_backlight_bus overlay quota_tree quota_v2'
releases=''
printf '  %-26s %-34s %s\n' module vermagic role
for name in $critical $optional; do
    ko="$TREE/lib/modules/$name.ko"
    if [ ! -f "$ko" ]; then
        printf '  %-26s %-34s %s\n' "$name" '(absent)' optional
        continue
    fi
    vm=$(modinfo -F vermagic "$ko" 2>/dev/null | awk '{print $1}')
    if [ -z "$vm" ]; then
        vm=$(strings "$ko" | sed -n 's/^vermagic=//p' | head -1 | awk '{print $1}')
    fi
    role=optional
    case " $critical " in
        *" $name "*) role=critical; releases="$releases ${vm:-unknown}" ;;
    esac
    printf '  %-26s %-34s %s\n' "$name" "${vm:-unknown}" "$role"
done

wanted="${ARCH_KERNEL_RELEASE:-}"
if [ -n "$wanted" ]; then
    echo "  required release: $wanted"
    bad=0
    for r in $releases; do
        [ "$r" = "$wanted" ] || { echo "  MISMATCH: critical module is '$r', expected '$wanted'" >&2; bad=1; }
    done
    [ "$bad" = 0 ] || {
        echo 'error: the modules the Arch path loads do not match the kernel that runs it.' >&2
        echo '       rebuild them against that kernel, or pass ARCH_MODULE_DIR=<dir with matching *.ko>' >&2
        exit 1
    }
elif [ "$(echo "$releases" | tr ' ' '\n' | sort -u | grep -c .)" -gt 1 ]; then
    echo 'error: the arch-critical modules disagree about the kernel release:' >&2
    for r in $releases; do echo "       $r" >&2; done
    echo '       set ARCH_KERNEL_RELEASE=<uname -r of the boot kernel> to make this a hard check' >&2
    exit 1
fi
# Optional modules only serve the Alpine desktop subshell that the Arch hook
# runs before; a stale one degrades that path but cannot break switch_root.
for name in $optional; do
    ko="$TREE/lib/modules/$name.ko"
    [ -f "$ko" ] || continue
    vm=$(modinfo -F vermagic "$ko" 2>/dev/null | awk '{print $1}')
    [ -n "$vm" ] || vm=$(strings "$ko" | sed -n 's/^vermagic=//p' | head -1 | awk '{print $1}')
    if [ -n "$wanted" ] && [ "$vm" != "$wanted" ]; then
        echo "  warn: optional module $name is $vm (kernel is $wanted); the Alpine desktop path may lose it"
    fi
done
printf '%s\n' "$(echo "$releases" | sed 's/^ //' | tr ' ' '\n' | sort -u | tr '\n' ' ')" > "$TREE/etc/mrr-arch-kernel-release"
echo "  recorded: $(cat "$TREE/etc/mrr-arch-kernel-release")"

say 'verifying'
# The injected scripts are POSIX sh; busybox ash is the interpreter they will
# actually run under, so syntax-check them with the initramfs' own shell.
for f in mrr-mount-arch mrr-unmount-arch mrr-switch-to-arch mrr-start-arch \
         mrr-install-arch mrr-arch-boot; do
    if qemu-aarch64-static -L "$TREE" "$TREE/bin/busybox" sh -n "$TREE/bin/$f"; then
        echo "  ok   /bin/$f"
    else
        echo "  FAIL /bin/$f"; exit 1
    fi
done
qemu-aarch64-static -L "$TREE" "$TREE/bin/busybox" sh -n "$TREE/init" && echo '  ok   /init'
grep -n 'mrr-start-arch' "$TREE/init" | head -3

say 'repacking'
( cd "$TREE" && find . -print0 | sort -z | cpio --null -o --format=newc --owner=0:0 2>/dev/null ) |
    gzip -9 > "$ART/$OUT_NAME"
ls -la "$ART/$OUT_NAME"
echo "entries: $(gzip -dc "$ART/$OUT_NAME" | cpio -it 2>/dev/null | wc -l)"
echo 'done'
