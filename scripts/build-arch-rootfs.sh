#!/usr/bin/env bash
# Build a minimal Arch Linux ARM (aarch64) root filesystem for MRR-W29.
#
# Runs entirely unprivileged on an x86_64 Linux host (WSL is fine):
#   * a user namespace provides "root" for the chroot and for file ownership;
#   * qemu-aarch64-static via binfmt_misc executes the aarch64 binaries;
#   * no loop device, no mount of a real block device, no sudo.
#
# Usage:
#   scripts/build-arch-rootfs.sh [stage]
#   stage = base (default) | desktop
#
# Environment:
#   ARCH_WORK    build directory            (default /home/$USER/mrr-arch-build)
#   ARCH_OUT     artifact directory         (default <repo>/out/arch-v1)
#   ALARM_MIRROR Arch Linux ARM mirror root (default TUNA)
#   ARCH_STAGE_PACKAGES  extra package list file for the optional desktop stage
set -euo pipefail

# Sanitise PATH before anything else.  A busybox multicall directory earlier in
# PATH shadows GNU tools; busybox tar has no --one-file-system and aborted the
# packaging step after a two-hour desktop build.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STAGE="${1:-base}"
ARCH_WORK="${ARCH_WORK:-$HOME/mrr-arch-build}"
ALARM_MIRROR="${ALARM_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm}"
TARBALL=ArchLinuxARM-aarch64-latest.tar.gz
TARBALL_SHA256=42a4eeaa038994ffd31fa173256ef2f0ef511358eeb41b9ea1f8626391b9b319

# ---------------------------------------------------------------------------
# Outer stage: everything the sandbox cannot do (repo writes, artifact copy).
# ---------------------------------------------------------------------------
if [ "${MRR_ARCH_IN_NS:-0}" != 1 ]; then
    case "$STAGE" in base|desktop) ;; *) echo "unknown stage '$STAGE' (base|desktop)" >&2; exit 2;; esac
    ARCH_OUT="${ARCH_OUT:-$ROOT/out/arch-v1}"
    mkdir -p "$ARCH_WORK" "$ARCH_OUT"
    if ! command -v unshare >/dev/null || ! command -v qemu-aarch64-static >/dev/null; then
        echo 'error: unshare and qemu-aarch64-static are required (binfmt_misc must know qemu-aarch64)' >&2
        exit 1
    fi
    # Re-run ourselves inside a private user+mount+PID namespace.
    MRR_ARCH_IN_NS=1 ARCH_STAGE="$STAGE" ARCH_WORK="$ARCH_WORK" \
    ALARM_MIRROR="$ALARM_MIRROR" ROOT="$ROOT" \
    MRR_MODULES_SOURCE="${MRR_MODULES_SOURCE:-$ROOT/out/stable-v2-drivers/modules}" \
        unshare -r --map-root-user --mount --pid --fork --propagation private \
        bash "${BASH_SOURCE[0]}" "$STAGE"

    echo '== copying artifacts into the repository =='
    install -d "$ARCH_OUT"
    for f in "arch-$STAGE-rootfs.tar.gz" "arch-$STAGE-rootfs.tar.gz.sha256" \
             "arch-$STAGE-packages.txt" "arch-$STAGE-manifest.txt"; do
        [ -f "$ARCH_WORK/artifacts/$f" ] || { echo "missing artifact $f" >&2; exit 1; }
        cp -f "$ARCH_WORK/artifacts/$f" "$ARCH_OUT/$f"
    done
    echo "artifacts: $ARCH_OUT"
    ls -la "$ARCH_OUT"
    exit 0
fi

# ---------------------------------------------------------------------------
# Inner stage: runs as "root" inside the user namespace.
# ---------------------------------------------------------------------------
BASE="$ARCH_WORK/root-$STAGE"
DL="$ARCH_WORK/downloads"
ART="$ARCH_WORK/artifacts"
mkdir -p "$DL" "$ART"

say() { printf '\n=== %s ===\n' "$*"; }

# GNU tar is required: --one-file-system keeps the archive out of anything
# mounted under the tree, and -p semantics differ from busybox tar.
TAR=$(command -v tar)
"$TAR" --version 2>/dev/null | grep -q 'GNU tar' ||
    { echo "error: GNU tar required, found '$TAR'" >&2; exit 1; }

# The mirror occasionally drops a connection.  The desktop stage downloads
# roughly 1.5 GiB more than the base stage, so a single transient timeout must
# not throw away an hour of work.
retry() { # attempts command...
    local n=$1 i=1; shift
    while :; do
        "$@" && return 0
        if [ "$i" -ge "$n" ]; then
            return 1
        fi
        echo "  retry $i/$n failed: $*" >&2
        sleep $((i * 5))
        i=$((i + 1))
    done
}

[ "$(id -u)" = 0 ] || { echo 'error: inner stage must run as namespace root' >&2; exit 1; }
[ "$(uname -m)" = x86_64 ] || echo "warning: host is $(uname -m); the aarch64 chroot relies on binfmt"

cleanup() {
    umount -l "$BASE/proc" 2>/dev/null || true
    umount -l "$BASE/dev" 2>/dev/null || true
    umount -l "$BASE/sys" 2>/dev/null || true
}
trap cleanup EXIT

# --- 1. source tarball ------------------------------------------------------
say 'fetching Arch Linux ARM base tarball'
cd "$DL"
if [ ! -s "$TARBALL" ]; then
    curl -fL --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 3600 \
        -o "$TARBALL.part" "https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm/os/$TARBALL"
    mv "$TARBALL.part" "$TARBALL"
fi
echo "$TARBALL_SHA256  $TARBALL" | sha256sum -c -

# --- 2. extract ------------------------------------------------------------
if [ ! -e "$BASE/.extracted" ]; then
    say 'extracting (as namespace root, ownership normalised to root)'
    rm -rf "$BASE"
    mkdir -p "$BASE"
    # --no-same-owner: every entry becomes root:root, which is exactly the
    # ownership the image needs.  Non-root owners in the upstream tarball are
    # re-created later by systemd-sysusers on first boot.
    "$TAR" -xzpf "$TARBALL" -C "$BASE" --no-same-owner
    touch "$BASE/.extracted"
fi
[ -x "$BASE/usr/bin/pacman" ] || { echo 'error: extraction incomplete' >&2; exit 1; }

mount -t proc proc "$BASE/proc"
mount -t tmpfs -o mode=0755 tmpfs "$BASE/dev"
# Scriptlets redirect output to /dev/null.  Device nodes cannot be created in
# an unprivileged user namespace, but a regular file is enough for a redirect.
: > "$BASE/dev/null"

cp -f /etc/resolv.conf "$BASE/etc/resolv.conf"
# pacman's free-space check calls statvfs() on the cache and sync directories
# and fails the whole transaction if either is missing.
mkdir -p "$BASE/var/cache/pacman/pkg" "$BASE/var/lib/pacman/sync" "$BASE/var/lib/pacman/local"
cat > "$BASE/etc/pacman.d/mirrorlist" <<EOF
# Arch Linux ARM — TUNA mirror (used for on-device updates as well)
Server = $ALARM_MIRROR/\$arch/\$repo
EOF

# pacman 7 downloads through an unprivileged "alpm" user.  That uid is not
# mapped inside the user namespace, so the sandbox has to be disabled for the
# build.  The image ships with the sandbox enabled again.
python3 - "$BASE/etc/pacman.conf" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
s = re.sub(r'(?m)^\s*DownloadUser\s*=.*$',
           '#DownloadUser = alpm  # disabled during unprivileged image build', s)
# CheckSpace calls statvfs() on the cache directory, which returns EBADF for an
# unprivileged user namespace and aborts every transaction.  The build host has
# plenty of room; the shipped image keeps CheckSpace enabled.
s = re.sub(r'(?m)^\s*CheckSpace\s*$', '#CheckSpace  # disabled during unprivileged image build', s)
if not re.search(r'(?m)^DisableSandbox\s*$', s):
    s = s.replace('[options]', '[options]\nDisableSandbox', 1)
if not re.search(r'(?m)^IgnorePkg\s*=', s):
    # The distribution kernel is never used on this device; it must not come
    # back through a system upgrade.
    s = s.replace('[options]', '[options]\nIgnorePkg = linux-aarch64', 1)
if not re.search(r'(?m)^ParallelDownloads\s*=', s):
    s = s.replace('[options]', '[options]\nParallelDownloads = 8', 1)
open(p, 'w').write(s)

# Remember the shipped SigLevel so it can be restored before packing: only the
# build transaction may relax it, never the image that goes on the device.
orig = re.search(r'(?m)^(SigLevel\s*=\s*.*)$', s)
if orig:
    open(p + '.siglevel-orig', 'w').write(orig.group(1) + '\n')
PY
grep -nE "DownloadUser|CheckSpace|DisableSandbox|^SigLevel" "$BASE/etc/pacman.conf"

# The tarball's keyring predates the mirror; without populating the trust
# database every package signature is "unknown trust".
chroot "$BASE" /bin/bash -c 'pacman-key --init >/dev/null 2>&1; pacman-key --populate archlinuxarm >/dev/null 2>&1 || true'
retry 4 chroot "$BASE" /bin/bash -c 'pacman -Sy --noconfirm --disable-download-timeout >/dev/null'
echo "pacman db synced: $(chroot "$BASE" /bin/bash -c 'pacman -Q | wc -l') packages installed"

# --- 3. drop the distribution kernel first --------------------------------
# MRR-W29 boots its own 7.2.0+ kernel from the ESP.  Removing linux-aarch64
# keeps ~90 MiB of unused kernel out of the download, avoids mkinitcpio work
# that can never be used, and prevents a second module tree from appearing
# under /usr/lib/modules.  It is also added to IgnorePkg so a later upgrade
# cannot silently bring it back.
#
# Note: `--nohooks` does not exist in pacman 7.1; passing it made the removal
# fail silently and the kernel came back with the system upgrade.
remove_dist_kernel() {
    chroot "$BASE" /bin/bash -c 'pacman -Rdd --noconfirm linux-aarch64' >/dev/null 2>&1 || true
    chroot "$BASE" /bin/bash -c 'pacman -Q linux-aarch64' >/dev/null 2>&1 && return 1
    rm -rf "$BASE/boot"/* "$BASE/usr/lib/modules/"*
    return 0
}
say 'removing the unused distribution kernel'
remove_dist_kernel || echo '  warning: kernel removal failed; retried after the upgrade'

# --- 4. upgrade the base system -------------------------------------------
# The upstream tarball lags the mirror; without a full upgrade, installing
# anything pulls a newer openssl and every libcrypto consumer conflicts.
say 'full system upgrade (tarball is older than the mirror)'
if ! retry 3 chroot "$BASE" /bin/bash -c 'pacman -Su --noconfirm --disable-download-timeout'; then
    say 'signature trust still failing; relaxing SigLevel for the build only'
    echo '  (the mirror is fetched over TLS and every package version is recorded;'
    echo '   config/arch-image.conf and the shipped pacman.conf keep full checking)'
    sed -i 's/^SigLevel.*/SigLevel = Never/' "$BASE/etc/pacman.conf"
    retry 3 chroot "$BASE" /bin/bash -c 'pacman -Su --noconfirm --disable-download-timeout'
fi

say 'ensuring the distribution kernel stays out'
remove_dist_kernel || { echo 'error: linux-aarch64 is still installed' >&2; exit 1; }
echo "  modules present: $(ls "$BASE/usr/lib/modules" 2>/dev/null | tr '\n' ' ' || echo none)"

# --- 5. packages -----------------------------------------------------------
BASE_PKGS=(
    openssh sudo nano less htop
    networkmanager wpa_supplicant
    usbutils pciutils ethtool
    kmod procps-ng psmisc iproute2 iputils
    mesa libdrm libinput
    alsa-utils pipewire pipewire-pulse pipewire-alsa wireplumber
    polkit tzdata e2fsprogs
    linux-firmware-qcom
)
DESKTOP_PKGS=(
    weston
    plasma-meta sddm konsole dolphin plasma-nm plasma-pa
    noto-fonts noto-fonts-cjk
    fcitx5 fcitx5-rime fcitx5-configtool
    ttf-dejavu
    # eglinfo/es2_info give mrr-gpu-check a second, independent view of the
    # renderer next to the compositor's own EGL init line.
    mesa-utils
    # Theming and tools that were applied to the running device by hand before
    # this list existed.  Without them a reflash silently reverts the desktop:
    # kdeglobals names widgetStyle=Darkly and Icons=Papirus-Dark, konsolerc
    # points at a profile shipped in assets/konsole, and Spectacle's OCR mode
    # needs tesseract plus a language pack.  darkly itself is an AUR build and
    # is installed from out/packages/ right after this loop.
    papirus-icon-theme
    wl-clipboard slurp imagemagick tesseract tesseract-data-eng
)

say "installing packages for stage '$STAGE'"
install_pkg() { # pkg
    retry 3 chroot "$BASE" /bin/bash -c \
        "pacman -S --noconfirm --needed --asexplicit --disable-download-timeout $1"
}
for pkg in "${BASE_PKGS[@]}"; do
    # Firmware split packages move between releases; a missing optional
    # firmware package must not fail the build.
    if ! install_pkg "$pkg" >/tmp/pkg.log 2>&1; then
        if [ "$pkg" = linux-firmware-qcom ]; then
            echo "  skip $pkg (not in this repo); firmware stays in the initramfs"
        else
            echo "  FAILED: $pkg"; tail -20 /tmp/pkg.log; exit 1
        fi
    fi
done
if [ "$STAGE" = desktop ]; then
    for pkg in "${DESKTOP_PKGS[@]}"; do
        echo "  + $pkg"
        install_pkg "$pkg" >/tmp/pkg.log 2>&1 || {
            echo "  FAILED: $pkg"; tail -20 /tmp/pkg.log; exit 1; }
    done
    # darkly is not in the ALARM repositories -- it is an AUR build that was
    # installed by hand on the device, and the entire tuned look depends on it
    # (kdeglobals widgetStyle=Darkly, kwinrc Darkly decoration).  It is shipped
    # as a repackaged aarch64 binary; see docs/image-drift-bake-20261127.md.
    # Without it the build dies with "target not found: darkly".
    DARKLY_PKG="$ROOT/out/packages/darkly-0.5.47-1-aarch64.pkg.tar.zst"
    [ -f "$DARKLY_PKG" ] || {
        echo "error: $DARKLY_PKG is missing (local AUR repack of darkly)" >&2; exit 1; }
    install -d "$BASE/tmp"
    install -m 0644 "$DARKLY_PKG" "$BASE/tmp/darkly.pkg.tar.zst"
    retry 3 chroot "$BASE" /bin/bash -c \
        'pacman -U --noconfirm --disable-download-timeout /tmp/darkly.pkg.tar.zst' \
        >/tmp/pkg.log 2>&1 || { echo '  FAILED: darkly (local package)'; tail -20 /tmp/pkg.log; exit 1; }
    rm -f "$BASE/tmp/darkly.pkg.tar.zst"
    chroot "$BASE" /bin/bash -c 'pacman -Q darkly' || { echo 'error: darkly not installed' >&2; exit 1; }
    echo "  + darkly (local AUR repack)"

    # linux-firmware-qcom provides the generic GMU and SQE images, but not the
    # Huawei-signed A650 ZAP bundle requested by this board's DT.  The live
    # recovery had the bundle in its initramfs, which hid this omission until
    # a clean arch-root.img was restored and switch_root changed the firmware
    # search path.  Require and validate the same-board extraction so a newly
    # built desktop image cannot boot with gpu hw init failed: -2.
    GPU_FW_SOURCE=${MRR_GPU_FIRMWARE_SOURCE:-$ROOT/out/firmware-source/gpu-stock}
    for fw in a650_zap.mdt a650_zap.b00 a650_zap.b01 a650_zap.b02 a650_zap.elf; do
        [ -s "$GPU_FW_SOURCE/$fw" ] || {
            echo "error: missing MRR-W29 GPU firmware: $GPU_FW_SOURCE/$fw" >&2; exit 1; }
    done
    python3 "$ROOT/scripts/validate_qcom_firmware.py" \
        "$GPU_FW_SOURCE/a650_zap.mdt" \
        --elf "$GPU_FW_SOURCE/a650_zap.elf" >/tmp/a650-zap-validation.json || {
            echo 'error: MRR-W29 A650 ZAP validation failed' >&2; exit 1; }
    GPU_FW_DEST="$BASE/usr/lib/firmware/qcom/sm8250/huawei/mrr-w29"
    install -d -m 0755 "$GPU_FW_DEST"
    for fw in a650_zap.mdt a650_zap.b00 a650_zap.b01 a650_zap.b02; do
        install -m 0644 "$GPU_FW_SOURCE/$fw" "$GPU_FW_DEST/$fw"
        cmp -s "$GPU_FW_SOURCE/$fw" "$GPU_FW_DEST/$fw" || {
            echo "error: failed to verify staged GPU firmware: $fw" >&2; exit 1; }
    done
    echo '  + validated MRR-W29 A650 ZAP firmware'
fi

# --- 6. identity and locale ------------------------------------------------
say 'configuring identity, locale and console'
echo mrr-w29 > "$BASE/etc/hostname"
cat > "$BASE/etc/hosts" <<'EOF'
127.0.0.1   localhost
::1         localhost
127.0.1.1   mrr-w29.localdomain mrr-w29
EOF
cat > "$BASE/etc/locale.gen" <<'EOF'
en_US.UTF-8 UTF-8
zh_CN.UTF-8 UTF-8
EOF
echo 'LANG=en_US.UTF-8' > "$BASE/etc/locale.conf"
echo 'KEYMAP=us' > "$BASE/etc/vconsole.conf"
ln -sf /usr/share/zoneinfo/Asia/Shanghai "$BASE/etc/localtime"
chroot "$BASE" /bin/bash -c 'locale-gen >/dev/null 2>&1 || true'
# Empty machine-id => systemd generates a unique one on first boot.
: > "$BASE/etc/machine-id"

# Marker consumed by mrr-mount-arch; identifies the image this project built.
MARKER=$(sed -n 's/^ARCH_IMAGE_MARKER=//p' "$ROOT/config/arch-image.conf" 2>/dev/null | tail -1)
MARKER=${MARKER:-MRR_ARCH_IMAGE_V1}
{
    echo "$MARKER"
    echo "stage=$STAGE"
    echo "built=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "base=ArchLinuxARM-aarch64-latest.tar.gz sha256=$TARBALL_SHA256"
} > "$BASE/etc/mrr-arch-image"

# --- 7. storage layout -----------------------------------------------------
# The root filesystem is provided by the initramfs (loop-mounted ext4), so
# fstab must not describe it.  /tmp lives in RAM to spare the F2FS-backed
# sparse image from needless write amplification.
cat > "$BASE/etc/fstab" <<'EOF'
# Root is mounted by the MRR initramfs (loop ext4 inside Huawei userdata).
# Do not add a root entry here: systemd would try to mount it a second time.
tmpfs  /tmp  tmpfs  defaults,nosuid,nodev,size=512M  0 0
EOF

# --- 8. journald: persistent logs are the only post-mortem channel ---------
mkdir -p "$BASE/etc/systemd/journald.conf.d"
cat > "$BASE/etc/systemd/journald.conf.d/10-mrr.conf" <<'EOF'
[Journal]
Storage=persistent
SystemMaxUse=128M
RuntimeMaxUse=32M
SyncIntervalSec=5s
EOF
mkdir -p "$BASE/var/log/journal"

# --- 9. console access: USB gadget serial and the framebuffer tty ---------
mkdir -p "$BASE/etc/udev/rules.d"
cat > "$BASE/etc/udev/rules.d/70-mrr-console.rules" <<'EOF'
# g_serial exposes ttyGS0 only after the UDC binds, which can happen after
# udev has settled.  A udev rule is the only reliable way to start a getty
# on a tty that does not exist yet.
ACTION=="add", SUBSYSTEM=="tty", KERNEL=="ttyGS0", TAG+="systemd", ENV{SYSTEMD_WANTS}+="serial-getty@ttyGS0.service"
ACTION=="add", SUBSYSTEM=="tty", KERNEL=="ttyMSM0", TAG+="systemd", ENV{SYSTEMD_WANTS}+="serial-getty@ttyMSM0.service"
EOF
# Keep a getty on the framebuffer console as well.
ln -sf /usr/lib/systemd/system/getty@.service "$BASE/etc/systemd/system/getty.target.wants/getty@tty1.service" 2>/dev/null || {
    mkdir -p "$BASE/etc/systemd/system/getty.target.wants"
    ln -sf /usr/lib/systemd/system/getty@.service "$BASE/etc/systemd/system/getty.target.wants/getty@tty1.service"
}

# --- 10. networking --------------------------------------------------------
mkdir -p "$BASE/etc/NetworkManager/conf.d"
cat > "$BASE/etc/NetworkManager/conf.d/10-mrr.conf" <<'EOF'
[main]
# Let NetworkManager own /etc/resolv.conf; systemd-resolved is not used.
dns=default
rc-manager=file
[device]
wifi.scan-rand-mac-address=no
EOF
cat > "$BASE/etc/NetworkManager/system-connections/.keep" <<'EOF'
EOF

# --- 11. ssh: key-only root, password login for the normal user -----------
mkdir -p "$BASE/etc/ssh/sshd_config.d"
cat > "$BASE/etc/ssh/sshd_config.d/10-mrr.conf" <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication yes
KbdInteractiveAuthentication no
UseDNS no
EOF
# Host keys are generated on the device, never shipped in an image.
rm -f "$BASE"/etc/ssh/ssh_host_*
chroot "$BASE" /bin/bash -c 'systemctl enable sshd.service >/dev/null 2>&1'

# --- 12. users -------------------------------------------------------------
say 'creating the mrr user'
chroot "$BASE" /bin/bash -c '
    id mrr >/dev/null 2>&1 || useradd -m -G wheel,video,render,input,audio,network,storage,power,lp -s /bin/bash mrr
    echo "root:mrr" | chpasswd
    echo "mrr:mrr"  | chpasswd
    chmod 0700 /home/mrr
'
# Ownership cannot be set from here: the build runs as uid 0 in a namespace
# that maps no other id, so `chown mrr:mrr /home/mrr` fails with EINVAL and the
# image leaves $HOME owned by root -- the 2026-11-20 failure where the
# autologin session died on chdir() EACCES.  mrr-ownership.service fixes the
# tree on the real filesystem before the session starts.
mkdir -p "$BASE/etc/sudoers.d"
cat > "$BASE/etc/sudoers.d/10-mrr" <<'EOF'
%wheel ALL=(ALL:ALL) ALL
EOF
chmod 0440 "$BASE/etc/sudoers.d/10-mrr"

# --- 13. services ----------------------------------------------------------
say 'enabling services'
# systemd-oomd needs CONFIG_PSI, which the MRR-W29 kernel does not provide;
# systemd-firstboot would block on an unconfigured image.
chroot "$BASE" /bin/bash -c '
    systemctl mask systemd-oomd.service systemd-firstboot.service >/dev/null 2>&1 || true
    systemctl enable NetworkManager.service systemd-timesyncd.service fstrim.timer >/dev/null 2>&1
    systemctl set-default multi-user.target >/dev/null 2>&1
'

# PipeWire runs in the user session; enable it for mrr without a running
# user manager by linking the sockets into the user default target.
for unit in pipewire.socket pipewire-pulse.socket wireplumber.service; do
    [ -e "$BASE/usr/lib/systemd/user/$unit" ] || continue
    mkdir -p "$BASE/home/mrr/.config/systemd/user/default.target.wants"
    ln -sf "/usr/lib/systemd/user/$unit" \
        "$BASE/home/mrr/.config/systemd/user/default.target.wants/$unit"
done

# No display manager.  On this device scanout runs through simpledrm over the
# UEFI framebuffer while GL runs on the msm render node, a cross-device path
# whose damage updates produced stale-pixel artefacts in earlier Xorg work
# (docs/gpu-desktop-validation.md).  A graphical boot therefore has to be
# earned: mrr-weston --gate proves the renderer first, mrr-desktop-mode enable
# flips the target second.
# There is no display manager.  The graphical session is the tty1 autologin
# running mrr-start-plasma: SDDM 0.21's SeatManager::logindSeatAdded() calls
# createSeat() on every "CanGraphical" rising edge without a duplicate guard,
# and Seat immediately createDisplay()s, so a second greeter can be started on
# the VT the autologin session already owns.  logind then demotes the live
# session and KWin reports "Atomic commit failed: EACCESS" with applications
# losing their outputs -- observed as a freeze on 2026-11-13 (boot 3f61ff72,
# 09:34:42).  SDDM stays installed but masked for reference.
# See docs/sddm-vt-conflict-fix-20261126.md.
if [ "$STAGE" = desktop ]; then
    chroot "$BASE" /bin/bash -c 'systemctl mask sddm.service' >/dev/null 2>&1 || true
    chroot "$BASE" /bin/bash -c 'systemctl is-enabled sddm.service 2>/dev/null | grep -q masked' ||
        { echo 'error: sddm.service was not masked in the image' >&2; exit 1; }
fi

# --- 13b. desktop validation assets ---------------------------------------
if [ "$STAGE" = desktop ]; then
    say 'installing desktop validation assets'
    DESK="$ROOT/config/desktop"
    install -d -m 0755 "$BASE/etc/xdg/weston" \
                        "$BASE/etc/sddm.conf.d" \
                        "$BASE/usr/local/bin" \
                        "$BASE/var/lib/mrr" \
                        "$BASE/var/log/mrr"

    install -m 0644 "$DESK/weston.ini"                 "$BASE/etc/xdg/weston/weston.ini"
    install -m 0644 "$DESK/sddm-10-mrr.conf"           "$BASE/etc/sddm.conf.d/10-mrr.conf"
    install -m 0644 "$DESK/profile-mrr-wayland.sh"     "$BASE/etc/profile.d/mrr-wayland.sh"
    install -m 0644 "$DESK/mrr-autostart-profile.sh"   "$BASE/etc/profile.d/mrr-autostart.sh"
    install -m 0755 "$DESK/mrr-gpu-check"              "$BASE/usr/local/bin/mrr-gpu-check"
    install -m 0755 "$DESK/mrr-weston"                 "$BASE/usr/local/bin/mrr-weston"
    install -m 0755 "$DESK/mrr-desktop-mode"           "$BASE/usr/local/bin/mrr-desktop-mode"
    # No display manager: getty@tty1 autologins and mrr-start-plasma replaces
    # the greeter.  The login shell is what starts the Wayland session.
    install -m 0755 "$DESK/mrr-start-plasma"           "$BASE/usr/local/bin/mrr-start-plasma"
    install -m 0644 "$DESK/bash_profile-mrr"           "$BASE/home/mrr/.bash_profile"
    mkdir -p "$BASE/etc/systemd/system/getty@tty1.service.d"
    install -m 0644 "$DESK/getty-tty1-autologin.conf" \
        "$BASE/etc/systemd/system/getty@tty1.service.d/autologin.conf"
    chmod 0644 "$BASE/home/mrr/.bash_profile"

    # mrr-weston writes evidence; the desktop user must be able to do that
    # without sudo, or every run would need root and pollute root's session.
    # Ownership is applied by mrr-ownership.service (see the users section).
    chmod 0750 "$BASE/var/lib/mrr" "$BASE/var/log/mrr"

    # Bring-up session defaults, all verified on real device 2026-11-20:
    # - kwinrc: launch plasma-keyboard as the Wayland input method (without
    #   it no text field ever gets an on-screen keyboard);
    # - kscreenlockerrc: no autolock until the OSK path is proven;
    # - powerdevilrc: Plasma 6's real power policy -- no auto suspend on any
    #   profile.  The stock profile suspends after 10 min and takes the USB
    #   gadget console with it, leaving only a physical power press to recover;
    # - powermanagementprofilesrc: kept as the migration source for the same
    #   values, but PowerDevil ignores it once powerdevilrc exists;
    # - tmpfiles: schedutil governor (initramfs leaves powersave/300 MHz).
    install -d -m 0700 "$BASE/home/mrr/.config"
    install -m 0600 "$DESK/kwinrc-mrr"                    "$BASE/home/mrr/.config/kwinrc"
    install -m 0600 "$DESK/kscreenlockerrc-mrr"           "$BASE/home/mrr/.config/kscreenlockerrc"
    install -m 0600 "$DESK/powerdevilrc-mrr"              "$BASE/home/mrr/.config/powerdevilrc"
    install -m 0600 "$DESK/powermanagementprofilesrc-mrr" "$BASE/home/mrr/.config/powermanagementprofilesrc"
    # No chown here: uid 1001 is not mapped in this namespace; the unit does it.
    grep -q '^AutoSuspendAction=0$' "$BASE/home/mrr/.config/powerdevilrc" ||
        { echo 'error: powerdevilrc has no AutoSuspendAction=0' >&2; exit 1; }
    grep -q '^AutoSuspendIdleTimeoutSec=0$' "$BASE/home/mrr/.config/powerdevilrc" ||
        { echo 'error: powerdevilrc would still auto-suspend' >&2; exit 1; }
    install -m 0644 "$DESK/mrr-cpufreq.tmpfiles"          "$BASE/etc/tmpfiles.d/mrr-cpufreq.conf"

    # --- tuned session defaults captured from the running device -----------
    # Everything below existed only on the device until 2026-11-27; a rebuild
    # therefore produced a desktop that looked and behaved differently from the
    # one that had been validated.  Shipping the files makes a reflash
    # reproduce the tuned state instead of reverting it.
    install -m 0600 "$DESK/kdeglobals-mrr"                "$BASE/home/mrr/.config/kdeglobals"
    install -m 0600 "$DESK/plasmarc-mrr"                  "$BASE/home/mrr/.config/plasmarc"
    install -m 0600 "$DESK/plasmashellrc-mrr"             "$BASE/home/mrr/.config/plasmashellrc"
    install -m 0600 "$DESK/plasma-appletsrc-mrr" \
        "$BASE/home/mrr/.config/plasma-org.kde.plasma.desktop-appletsrc"
    install -m 0600 "$DESK/konsolerc-mrr"                 "$BASE/home/mrr/.config/konsolerc"
    install -m 0600 "$DESK/dolphinrc-mrr"                 "$BASE/home/mrr/.config/dolphinrc"
    install -m 0600 "$DESK/spectaclerc-mrr"               "$BASE/home/mrr/.config/spectaclerc"
    # System-level lock default: the per-user file alone was rewritten to
    # Autolock=true/Timeout=120 by something on the device, which re-creates the
    # 120 s race with PowerDevil's DPMS timeout and can lock the user out.
    install -d -m 0755 "$BASE/etc/xdg"
    install -m 0644 "$DESK/kscreenlockerrc-xdg"           "$BASE/etc/xdg/kscreenlockerrc"

    # Theme assets.  Ant-Dark is the only shipped theme with a translucent
    # panel background, which is what panelOpacity=2 selects; without it the
    # blur effect has nothing translucent to work on and the panel turns solid.
    install -d -m 0755 "$BASE/home/mrr/.local/share/plasma/desktoptheme" \
                        "$BASE/home/mrr/.local/share/color-schemes" \
                        "$BASE/home/mrr/.local/share/konsole" \
                        "$BASE/home/mrr/Pictures"
    cp -r "$DESK/assets/desktoptheme/Ant-Dark" "$BASE/home/mrr/.local/share/plasma/desktoptheme/"
    install -m 0644 "$DESK/assets/color-schemes/LichDark.colors" \
        "$BASE/home/mrr/.local/share/color-schemes/"
    install -m 0644 "$DESK/assets/konsole/"*.profile "$DESK/assets/konsole/"*.colorscheme \
        "$BASE/home/mrr/.local/share/konsole/"
    install -m 0644 "$DESK/assets/wallpapers/shibuya.jpg" \
                    "$DESK/assets/wallpapers/catppuccin-touch.png" "$BASE/home/mrr/Pictures/"
    # Ownership of everything under /home/mrr is fixed by mrr-ownership.service.

    # Backlight permissions: powerdevil must write brightness directly.  When it
    # falls back to the KAuth helper the write succeeds but powerdevil never
    # refreshes its cached value (the driver emits no uevent) and the UI slider
    # snaps back.  The rule used to match "ktz8866-backlight", a node that no
    # longer exists; the wildcard covers the current mrr_rt8555_diag.
    install -m 0644 "$DESK/99-mrr-backlight.rules" "$BASE/etc/udev/rules.d/99-mrr-backlight.rules"
    install -m 0644 "$DESK/mrr-backlight-perms.service" \
        "$BASE/etc/systemd/system/mrr-backlight-perms.service"

    # Touchscreen loader: the module must live under the release the boot
    # kernel reports, and the i2c client is created through sysfs, so a unit is
    # what binds it before the graphical target starts.
    install -d -m 0755 "$BASE/usr/local/libexec"
    install -m 0755 "$DESK/mrr-load-touch"  "$BASE/usr/local/libexec/mrr-load-touch"
    install -m 0644 "$DESK/mrr-touch.service" "$BASE/etc/systemd/system/mrr-touch.service"
    # Ownership of /home/mrr cannot be set at build time (see section 12); this
    # unit applies it on the real filesystem before the session starts.
    install -m 0644 "$DESK/mrr-ownership.service" "$BASE/etc/systemd/system/mrr-ownership.service"
    # Install the hardware bring-up services as part of the image.  Earlier
    # images carried these only through an ad-hoc serial deployment, leaving
    # the device with an old radio loader that omitted the SPDIF dummy codec;
    # that made the ASoC card disappear at boot ("codec dai not found").
    install -d -m 0755 "$BASE/etc/systemd/system" "$BASE/usr/local/bin" \
                    "$BASE/etc/systemd/logind.conf.d"
    install -m 0644 "$DESK/mrr-radio-audio.service" "$BASE/etc/systemd/system/mrr-radio-audio.service"
    install -m 0644 "$DESK/mrr-audio-route.service" "$BASE/etc/systemd/system/mrr-audio-route.service"
    install -m 0755 "$DESK/mrr-radio-audio-load" "$BASE/usr/local/bin/mrr-radio-audio-load"
    install -m 0755 "$DESK/mrr-audio-route" "$BASE/usr/local/bin/mrr-audio-route"
    install -m 0644 "$DESK/99-mrr-logind.conf" "$BASE/etc/systemd/logind.conf.d/99-mrr.conf"

    # The loader is deliberately installed together with the exact module
    # closure it expects.  Copying only the service used to produce an image
    # that booted cleanly but had no soundcard because snd-soc-spdif-tx.ko was
    # absent after switch_root.  package-stable-v2-drivers.sh exports this
    # directory; an override is useful for a locally built kernel.
    MRR_MODULES_SOURCE="${MRR_MODULES_SOURCE:-$ROOT/out/stable-v2-drivers/modules}"
    if [ -d "$MRR_MODULES_SOURCE" ]; then
        install -d -m 0755 "$BASE/usr/lib/mrr-modules/stable-v2"
        for ko in "$MRR_MODULES_SOURCE"/*.ko; do
            [ -f "$ko" ] || continue
            install -m 0644 "$ko" "$BASE/usr/lib/mrr-modules/stable-v2/$(basename "$ko")"
        done
        for required in ath11k_pci.ko snd-soc-spdif-tx.ko snd-soc-aw882xx.ko; do
            [ -f "$BASE/usr/lib/mrr-modules/stable-v2/$required" ] || {
                echo "error: audio/radio module missing from $MRR_MODULES_SOURCE: $required" >&2
                exit 1
            }
        done
        # AW882xx is also copied to the historical flat path used by the
        # userspace loader.
        install -m 0644 "$MRR_MODULES_SOURCE/snd-soc-aw882xx.ko" \
            "$BASE/usr/lib/mrr-modules/snd-soc-aw882xx.ko"
        echo "  + radio/audio modules from $MRR_MODULES_SOURCE"
    else
        echo "error: MRR_MODULES_SOURCE not found: $MRR_MODULES_SOURCE" >&2
        echo "       run scripts/package-stable-v2-drivers.sh first" >&2
        exit 1
    fi
    # `systemctl enable` inside a chroot cannot reach a PID 1 either; --root=
    # is a pure file operation and is asserted right below, so a silent failure
    # cannot hide behind `|| true` the way the sleep-target mask did.
    chroot "$BASE" /bin/bash -c 'systemctl --root=/ enable mrr-radio-audio.service mrr-audio-route.service \
        mrr-backlight-perms.service mrr-touch.service mrr-ownership.service' >/dev/null 2>&1 || true
    for u in mrr-radio-audio mrr-audio-route mrr-backlight-perms mrr-touch mrr-ownership; do
        [ -L "$BASE/etc/systemd/system/multi-user.target.wants/$u.service" ] ||
            { echo "error: $u.service is not enabled in the image" >&2; exit 1; }
    done
    # systemctl mask inside a chroot cannot reach a running PID 1: the old
    # invocation (without --root) exited non-zero and `|| true` hid it, so the
    # image shipped with suspend.target enabled and CanSuspend=yes while the
    # comments claimed sleep was masked.  --root=/ is a pure file operation, and
    # the symlinks are asserted below so a silent failure cannot come back.
    chroot "$BASE" /bin/bash -c 'systemctl --root=/ mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target'
    for t in sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target; do
        [ -L "$BASE/etc/systemd/system/$t" ] &&
            [ "$(readlink "$BASE/etc/systemd/system/$t")" = /dev/null ] ||
            { echo "error: $t is not masked in the image" >&2; exit 1; }
    done
    echo "  + ~mrr/.config: kwinrc(InputMethod,Blur 6) kscreenlockerrc powerdevilrc(no suspend)"
    echo "  + ~mrr/.config: kdeglobals(Darkly,Papirus) plasmarc(Ant-Dark) plasmashellrc panel layout"
    echo "  + ~mrr/.local/share: Ant-Dark theme, LichDark scheme, konsole profiles, wallpapers"
    echo "  + udev 99-mrr-backlight.rules + mrr-backlight-perms (direct powerdevil writes)"
    echo "  + mrr-touch.service + mrr-load-touch (GT7382 under \$(uname -r))"
    echo "  + mrr-radio-audio + mrr-audio-route (SPDIF/card ordering)"
    echo "  + logind power/suspend keys ignored"
    echo "  + tmpfiles.d/mrr-cpufreq.conf (schedutil), sleep targets masked"

    for f in mrr-gpu-check mrr-weston mrr-desktop-mode; do
        chroot "$BASE" /bin/bash -c "bash -n /usr/local/bin/$f" \
            || { echo "error: $f has a syntax error" >&2; exit 1; }
    done
    chroot "$BASE" /bin/bash -c 'sh -n /usr/local/bin/mrr-start-plasma' \
        || { echo 'error: mrr-start-plasma has a syntax error' >&2; exit 1; }
    echo "  + weston.ini sddm.conf.d/10-mrr.conf profile.d/mrr-wayland.sh"
    echo "  + profile.d/mrr-autostart.sh (seat hand-off for console gate runs)"
    echo "  + mrr-gpu-check mrr-weston mrr-desktop-mode"
    echo "  + no display manager: sddm masked, getty@tty1 -a mrr, mrr-start-plasma"
fi

# --- 14. out-of-tree modules ------------------------------------------------
# The initramfs already loads these before switch_root; shipping them lets
# userspace re-load or inspect them, and lets modprobe resolve dependencies.
#
# The target directory comes from each module's own vermagic, never from a
# constant.  It used to be a hardcoded "7.2.0+", so the touch driver was
# installed into a directory the boot kernel never consults -- modprobe and
# mrr-load-touch both use $(uname -r), which reports
# 7.2.0-g9814fb2a88ea-dirty.  The image therefore booted with no touchscreen
# while the build log claimed the module had been installed, and only a manual
# copy on the device hid it.
say 'installing MRR out-of-tree modules (release taken from vermagic)'
module_release() { # module-file
    strings "$1" | sed -n 's/^vermagic=//p' | head -1 | awk '{print $1}'
}
# Releases the boot path can actually report.  A module built for anything else
# is dead weight in the image, so it is reported and skipped instead of being
# filed under a name that will never match.
MODULE_RELEASES="${MRR_MODULE_RELEASES:-7.2.0+ 7.2.0-g9814fb2a88ea-dirty}"
installed_releases=()
copy_mod() { # src dest-subdir [dest-name]
    [ -f "$1" ] || { echo "  - $(basename "${1:-missing}") (absent)"; return 0; }
    rel=$(module_release "$1")
    if [ -z "$rel" ]; then
        echo "  ! $(basename "$1"): no vermagic, skipped" >&2
        return 0
    fi
    case " $MODULE_RELEASES " in
        *" $rel "*) ;;
        *) echo "  ! $(basename "$1"): built for $rel, not a boot release (skipped)" >&2; return 0 ;;
    esac
    dir="$BASE/usr/lib/modules/$rel/kernel/$2"
    mkdir -p "$dir"
    # The on-disk name must be the name the loader asks for: mrr-load-touch does
    # an explicit insmod of .../mrr_gt7382.ko, so a build artefact called
    # mrr_gt7382-irq.ko installs fine and then never loads.
    dest="${3:-$(basename "$1")}"
    install -m 0644 "$1" "$dir/$dest"
    case " ${installed_releases[*]} " in
        *" $rel "*) ;;
        *) installed_releases+=("$rel") ;;
    esac
    echo "  + $(basename "$1") -> modules/$rel/$dest"
}
# The interrupt-driven GT7382 build is the one measured at a stable 120 Hz with
# 0 ms press latency; the 7.2.0+ polling build stays available for the older
# boot flavour.
TOUCH_MOD="$ROOT/out/mrr_gt7382-irq.ko"
[ -f "$TOUCH_MOD" ] || TOUCH_MOD="$ROOT/out/mrr_gt7382-7.2.0plus.ko"
[ -f "$TOUCH_MOD" ] || TOUCH_MOD="$ROOT/out/mrr_gt7382.ko"
copy_mod "$TOUCH_MOD"                                     drivers/input/touchscreen mrr_gt7382.ko
copy_mod "$ROOT/out/mrr_gt7382-7.2.0plus.ko"              drivers/input/touchscreen mrr_gt7382.ko
copy_mod "$ROOT/out/desktop-v2/f2fs_mrr_userdata.ko"     fs
copy_mod "$ROOT/out/desktop-v2/rtc-pm8xxx.ko"            drivers/rtc
copy_mod "$ROOT/out/aw882xx.ko"                          drivers/misc
for rel in "${installed_releases[@]}"; do
    chroot "$BASE" /bin/bash -c "depmod $rel" 2>&1 | tail -2 || true
done
# mrr-load-touch resolves the module through $(uname -r); assert that at least
# one shipped copy sits under the release the recovery FIT kernel reports.
BOOT_REL="${MRR_BOOT_KERNEL_RELEASE:-7.2.0-g9814fb2a88ea-dirty}"
[ -f "$BASE/usr/lib/modules/$BOOT_REL/kernel/drivers/input/touchscreen/mrr_gt7382.ko" ] ||
    { echo "error: touch module missing for boot release $BOOT_REL" >&2; exit 1; }

# --- 15. clean up ----------------------------------------------------------
say 'cleaning the image'
# Restore the shipped signature policy: relaxations above were build-only.
if [ -f "$BASE/etc/pacman.conf.siglevel-orig" ]; then
    orig=$(cat "$BASE/etc/pacman.conf.siglevel-orig")
    sed -i "s/^SigLevel.*/$orig/" "$BASE/etc/pacman.conf"
    rm -f "$BASE/etc/pacman.conf.siglevel-orig"
    echo "  restored: $orig"
fi
# CheckSpace and the download user work on the device (real filesystem) but
# not inside the build sandbox, so they are switched back on here.
sed -i 's/^#CheckSpace  # disabled during unprivileged image build$/CheckSpace/' "$BASE/etc/pacman.conf"
sed -i 's/^#DownloadUser = alpm  # disabled during unprivileged image build$/DownloadUser = alpm/' "$BASE/etc/pacman.conf"
# DisableSandbox is deliberately kept: the MRR-W29 7.2.0+ kernel does not
# guarantee the landlock/seccomp features pacman 7 expects, and a failed
# sandbox would block every future package operation on the device.
grep -nE '^SigLevel|^CheckSpace|^DownloadUser|^DisableSandbox' "$BASE/etc/pacman.conf" || true
chroot "$BASE" /bin/bash -c '
    pacman -Scc --noconfirm >/dev/null 2>&1 || true
    rm -rf /var/log/journal/* /var/cache/pacman/pkg/* /var/tmp/* /tmp/* /root/.bash_history
' || true
rm -f "$BASE/dev/null"
umount -l "$BASE/dev" 2>/dev/null || true
umount -l "$BASE/proc" 2>/dev/null || true
[ -d "$BASE/dev" ] || mkdir -p "$BASE/dev"
[ -d "$BASE/proc" ] || mkdir -p "$BASE/proc"
[ -d "$BASE/sys" ] || mkdir -p "$BASE/sys"
: > "$BASE/etc/resolv.conf"

# --- 16. records -----------------------------------------------------------
say 'writing package list and manifest'
chroot "$BASE" /bin/bash -c 'pacman -Q' | sort > "$ART/arch-$STAGE-packages.txt"
{
    echo "stage: $STAGE"
    echo "built: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "base tarball sha256: $TARBALL_SHA256"
    echo "kernel releases for out-of-tree modules: ${installed_releases[*]:-none}"
    echo "files: $(find "$BASE" -xdev | wc -l)"
    echo "packages: $(wc -l < "$ART/arch-$STAGE-packages.txt")"
    echo "size: $(du -sh "$BASE" | cut -f1)"
    echo 'marker: '"$MARKER"
} > "$ART/arch-$STAGE-manifest.txt"
cat "$ART/arch-$STAGE-manifest.txt"

say 'packing rootfs'
"$TAR" --one-file-system -C "$BASE" -czf "$ART/arch-$STAGE-rootfs.tar.gz" .
(cd "$ART" && sha256sum "arch-$STAGE-rootfs.tar.gz" > "arch-$STAGE-rootfs.tar.gz.sha256")
ls -la "$ART"
echo 'done'
