#!/usr/bin/env bash
set -euo pipefail

# Build the brightness-only candidate from the verified v23-audio2 payload.
# Run this from WSL; the kernel build/cache stays in /home/whyyds and only the
# resulting package is written into the Windows worktree.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE:-$ROOT/out/arch-flash-arch-disp-v23-audio2}"
PKG_NAME="${PKG_NAME:-arch-disp-v23-rt8555}"
OUT="${OUT:-$ROOT/out/arch-flash-$PKG_NAME}"
DTB="${DTB:-$ROOT/.scratch/v23-rt8555.dtb}"
IMAGE="${IMAGE:-$BASE/Image-mrr-w29}"
INITRAMFS="${INITRAMFS:-$BASE/initramfs-v23-audio2.img}"
RECOVERY_BASE="${RECOVERY_BASE:-$BASE/recovery-v23-audio2.img}"
VBMETA_BASE="${VBMETA_BASE:-$BASE/recovery_vbmeta-v23-audio2-unlocked.img}"
KERNEL_SRC="${KERNEL_SRC:-/home/whyyds/matepad-linux-kernel}"
KBUILD_OUTPUT="${KBUILD_OUTPUT:-/home/whyyds/matepad-linux-build-gravity-v1}"
MODULE_BUILD="${MODULE_BUILD:-/home/whyyds/mrr-rt8555-v23-build}"
MODULE_PREBUILT="${MODULE_PREBUILT:-}"
KERNEL_LOCALVERSION="${KERNEL_LOCALVERSION:--g9814fb2a88ea-dirty}"
AUTOLOAD_AUDIO="${AUTOLOAD_AUDIO:-0}"
REFGEN_MODULE="${REFGEN_MODULE:-$ROOT/linux/drivers/regulator/qcom-refgen-regulator.ko}"
LOAD_REFGEN="${LOAD_REFGEN:-0}"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
FIT_OFFSET=33554432
RECOVERY_SIZE=100663296
WORK="$(mktemp -d /tmp/mrr-v23-rt8555.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

for f in "$RECOVERY_BASE" "$VBMETA_BASE" "$IMAGE" "$INITRAMFS" "$DTB" "$MKIMAGE" "$REFGEN_MODULE"; do
  [[ -s "$f" ]] || { echo "missing $f" >&2; exit 1; }
done
[[ ! -e "$OUT" ]] || { echo "refusing to overwrite $OUT" >&2; exit 1; }
mkdir -p "$OUT"

# Build against the exact v23 Image configuration.  Do not pass vmlinux.symvers
# as KBUILD_EXTRA_SYMBOLS: this tree already has the matching Module.symvers.
if [[ -n "$MODULE_PREBUILT" ]]; then
  MODULE="$MODULE_PREBUILT"
else
  mkdir -p "$MODULE_BUILD"
  cp "$ROOT/drivers/mrr-rt8555/Makefile" "$ROOT/drivers/mrr-rt8555/mrr_rt8555.c" "$MODULE_BUILD/"
  make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
    LOCALVERSION="$KERNEL_LOCALVERSION" M="$MODULE_BUILD" modules >/dev/null
  MODULE="$MODULE_BUILD/mrr_rt8555.ko"
fi
[[ -s "$MODULE" ]] || { echo "module build failed" >&2; exit 1; }

# Start with the known-good v23 ramdisk.  Remove the old KTZ/bus experiment,
# install the vermagic-matched paired RT8555 driver, and leave the built-in
# qcom GENI I2C controller untouched.
ROOTFS="$WORK/root"
mkdir -p "$ROOTFS"
gzip -dc "$INITRAMFS" | (cd "$ROOTFS" && cpio -idm --quiet)
rm -f "$ROOTFS/lib/modules/mrr_backlight_bus.ko" "$ROOTFS/lib/modules/mrr_rt8555.ko"
install -D -m 0644 "$MODULE" "$ROOTFS/lib/modules/mrr_rt8555.ko"
if [[ "$LOAD_REFGEN" = 1 ]]; then
  install -D -m 0644 "$REFGEN_MODULE" "$ROOTFS/lib/modules/qcom-refgen-regulator.ko"
fi
# The v9e/v102 speaker fixes depend on the v90 module closure and its strict
# ADSP startup order. Start it before the initramfs hands off to Arch; loading
# after switch_root is too late because the module paths live in the initramfs.
# Do not run it synchronously: a stuck q6/remoteproc insmod must never prevent
# getty or the Arch handoff from running. AUDIO_LOAD_TIMEOUT is deliberately
# bounded so a bad audio closure degrades to desktop-without-audio instead of
# producing the previous "no desktop, no serial" failure.
if [[ "$AUTOLOAD_AUDIO" = 1 && -x "$ROOTFS/bin/load-v90-audio" && -f "$ROOTFS/init" ]]; then
  awk '
    /# --- Arch Linux ARM branch/ && !done {
      print "# Load the proven v90/v102 audio closure without blocking desktop handoff."
      print "if [ -x /bin/load-v90-audio ]; then"
      print "  audio_timeout=\${AUDIO_LOAD_TIMEOUT:-30}"
      print "  ( /bin/load-v90-audio > /run/audio-load.log 2>&1; echo \$? > /run/audio-load.rc ) &"
      print "  audio_pid=\$!"
      print "  audio_wait=0"
      print "  while [ \$audio_wait -lt \$audio_timeout ] && kill -0 \$audio_pid 2>/dev/null; do"
      print "    sleep 1"
      print "    audio_wait=\$((audio_wait + 1))"
      print "  done"
      print "  if kill -0 \$audio_pid 2>/dev/null; then"
      print "    kill -TERM \$audio_pid 2>/dev/null || true"
      print "    sleep 1"
      print "    kill -KILL \$audio_pid 2>/dev/null || true"
      print "    echo timeout > /run/audio-load.rc"
      print "    echo '\''audio module closure timed out; desktop handoff continues'\'' > /dev/console"
      print "  else"
      print "    wait \$audio_pid 2>/dev/null || true"
      print "    if [ \"\$(cat /run/audio-load.rc 2>/dev/null)\" != 0 ]; then"
      print "      echo '\''audio module closure failed; see /run/audio-load.log'\'' > /dev/console"
      print "    fi"
      print "  fi"
      print "fi"
      done=1
    }
    index($0, "if /bin/mrr-start-arch; then") && !audio_log_saved {
      print
      print "  if [ -d /run/mrr-arch-root/var/log ]; then"
      print "    cp /run/audio-load.log /run/audio-load.rc /run/mrr-arch-root/var/log/ 2>/dev/null || true"
      print "  fi"
      audio_log_saved=1
      next
    }
    { print }
  ' "$ROOTFS/init" > "$ROOTFS/init.audio" && mv "$ROOTFS/init.audio" "$ROOTFS/init"
fi
# v9e keeps CONFIG_REGULATOR_QCOM_REFGEN=m while the v23 DTB enables both DSI
# controllers and wires their refgen-supply.  The old initramfs omitted this
# module, leaving both DSI nodes forever deferred and producing a black screen.
# Load only this display dependency; it is independent of the experimental
# v9e/v102 audio closure.
if [[ "$LOAD_REFGEN" = 1 && -f "$ROOTFS/init" ]]; then
  awk '
    /\/sbin\/getty -L -n -l \/bin\/mrr-serial-shell/ { in_getty=1; print; next }
    in_getty && /^\) &/ && !refgen {
      print
      print "( insmod /lib/modules/qcom-refgen-regulator.ko > /run/refgen-load.log 2>&1; echo \$? > /run/refgen-load.rc ) &"
      print "refgen_pid=\$!"
      print "refgen_wait=0"
      print "while [ \$refgen_wait -lt 10 ] && kill -0 \$refgen_pid 2>/dev/null; do"
      print "  sleep 1"
      print "  refgen_wait=\$((refgen_wait + 1))"
      print "done"
      print "if kill -0 \$refgen_pid 2>/dev/null; then"
      print "  kill -TERM \$refgen_pid 2>/dev/null || true"
      print "  echo timeout > /run/refgen-load.rc"
      print "fi"
      refgen=1
      next
    }
    { print }
  ' "$ROOTFS/init" > "$ROOTFS/init.refgen" && mv "$ROOTFS/init.refgen" "$ROOTFS/init"
fi
cat > "$ROOTFS/bin/mrr-start-backlight" <<'EOF'
#!/bin/sh
# Paired RT8555 probe.  GENI I2C is built into the v23 kernel, so do not load
# the stale i2c-qcom-geni module from the older v90 ramdisk.
set -eu
[ -d /sys/class/backlight/mrr_rt8555_diag ] && exit 0
attempt=0
while [ "$attempt" -lt 30 ]; do
    if [ -d /sys/bus/i2c/devices/i2c-11 ] && [ -d /sys/bus/i2c/devices/i2c-2 ]; then
        if insmod /lib/modules/mrr_rt8555.ko; then
            if [ -d /sys/class/backlight/mrr_rt8555_diag ]; then
                echo 'MRR paired backlight ready'
                exit 0
            fi
        fi
        echo 'RT8555 module loaded but no paired backlight device' >&2
        break
    fi
    attempt=$((attempt + 1))
    sleep 1
done
ls /sys/bus/i2c/devices > /run/i2c-devices.txt 2>/dev/null || true
echo 'Backlight probe timed out; firmware brightness remains in use' >&2
exit 1
EOF
chmod 0755 "$ROOTFS/bin/mrr-start-backlight"

RAMDISK="$WORK/initramfs-$PKG_NAME.img"
(cd "$ROOTFS" && find . -print0 | cpio --null -o -H newc --quiet | gzip -9n > "$RAMDISK")

gzip -n -c "$IMAGE" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 $PKG_NAME (v23-audio2 + paired RT8555)";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$RAMDISK"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/$PKG_NAME.its" "$WORK/fit.img" >/dev/null
FIT_SIZE="$(stat -c%s "$WORK/fit.img")"
(( FIT_SIZE <= RECOVERY_SIZE - FIT_OFFSET )) || { echo "FIT too large" >&2; exit 1; }
head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"
head -c "$FIT_OFFSET" "$RECOVERY_BASE" > "$WORK/base-head"
head -c "$FIT_OFFSET" "$OUT/recovery-$PKG_NAME.img" > "$WORK/out-head"
cmp -s "$WORK/base-head" "$WORK/out-head"
cp "$VBMETA_BASE" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp "$IMAGE" "$OUT/Image-mrr-w29"
cp "$RAMDISK" "$OUT/initramfs-$PKG_NAME.img"
cp "$DTB" "$OUT/$PKG_NAME.dtb"
cp "$MODULE" "$OUT/mrr_rt8555.ko"
cp "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: v23-audio2 baseline with the minimal, verified RT8555 brightness fix.

The DTB is selected by DTB=$DTB.  For the audio candidate this adds only the
PRIMARY_TDM_RX_0 speaker CPU DAI and the WCD Playback link; no GPIO139 or
MI2S pinctrl change is included.

DTB changes from v23-audio2/v22.dtb only:
  - i2c@988000: remove QUP ICC properties, status okay, 400 kHz;
  - i2c@a8c000: remove QUP ICC properties and disable the nonresponsive KTZ8866 node;
  - qup-i2c2 and qup-i2c11 default pins: 8 mA + pull-up.
The panel's original backlight phandle is retained.  pri_mi2s_active/data0-pins
and GPIO139 are byte-for-byte unchanged.

The ramdisk removes mrr_backlight_bus.ko and installs mrr_rt8555.ko built
against the exact v23 kernel (7.2.0-g9814fb2a88ea-dirty).  The driver binds both
RT8555 devices at 0x31, verifies the 10-bit brightness write on both, and does
not touch GPIO/current/voltage/NVM.  It waits for i2c-11 and i2c-2; the I2C
controller is built-in, so no stale v90 I2C module is loaded.

Audio bootstrap: disabled by default.  The v9e/v102 /bin/load-v90-audio
closure is only injected when AUTOLOAD_AUDIO=1; it was validated on a
different DT/boot ordering and must not be allowed to block or destabilize
the v23 desktop baseline.  Experimental AUTOLOAD_AUDIO=1 builds still use a
bounded AUDIO_LOAD_TIMEOUT (default 30) and preserve audio-load.log/rc.

Display bootstrap: disabled by default.  Set LOAD_REFGEN=1 only for a kernel/
DT pair whose DSI nodes actually require the refgen module; injecting it into
the v23-audio2 baseline changes initramfs startup and can hide the serial
console before the desktop is ready.

FIT size: $FIT_SIZE bytes; first 32 MiB matches v23-audio2.
Kernel source artifact: $IMAGE
Rollback: $RECOVERY_BASE
EOF
(cd "$OUT" && sha256sum recovery-$PKG_NAME.img recovery_vbmeta-$PKG_NAME-unlocked.img \
  fit-$PKG_NAME.img Image-mrr-w29 initramfs-$PKG_NAME.img $PKG_NAME.dtb mrr_rt8555.ko > SHA256SUMS)
cat "$OUT/STATUS.txt"
cat "$OUT/SHA256SUMS"
