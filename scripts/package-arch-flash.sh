#!/usr/bin/env bash
# Assemble the Arch boot-test flash bundle (build only; never flashes).
#
# The bundle is a minimal-diff repack of the gravity-v17 recovery image that is
# flashed and verified on the device right now:
#
#   * kernel and DTB are byte-identical to v17 (same 7.2.0-g9814fb2a88ea kernel
#     whose vermagic the Arch modules were rebuilt against),
#   * only the ramdisk changes, to the Arch-branch initramfs,
#   * the first 32 MiB (stock ANDROID! header + UEFI/ESP stage) is copied
#     verbatim, so the boot chain that already works is untouched.
#
# Usage:
#   scripts/package-arch-flash.sh                 # build out/arch-v3
#   OUT=out/arch-v3-test scripts/package-arch-flash.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# NAME is inherited from the WSL environment, so the package uses its own key.
PKG_NAME="${PKG_NAME:-arch-v3}"
FIT_DESCRIPTION="${FIT_DESCRIPTION:-MRR-W29 $PKG_NAME Arch Linux ARM boot test (v17 kernel/DTB)}"
BASE="$ROOT/out/gravity-v17-hall-gyro-r2"
OUT="${OUT:-$ROOT/out/arch-flash-$PKG_NAME}"
RAMDISK="${RAMDISK:-$ROOT/out/arch-v3/initramfs-arch-v3.img}"
KERNEL="${KERNEL:-$BASE/Image-mrr-w29}"
DTB="${DTB:-$BASE/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dtb}"
RECOVERY_BASE="${RECOVERY_BASE:-$BASE/recovery-gravity-v17-hall-gyro.img}"
VBMETA_BASE="${VBMETA_BASE:-$BASE/recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img}"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
FIT_OFFSET="${FIT_OFFSET:-0x2000000}"      # 32 MiB: where v17 keeps its FIT
RECOVERY_SIZE="${RECOVERY_SIZE:-100663296}" # 96 MiB partition
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-arch-flash.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "error: $*" >&2; exit 1; }
for f in "$RAMDISK" "$KERNEL" "$DTB" "$RECOVERY_BASE" "$VBMETA_BASE"; do
    [ -s "$f" ] || die "missing input: $f"
done
[ -x "$MKIMAGE" ] || die "mkimage missing: $MKIMAGE"
if [ -e "$OUT" ]; then die "refusing to overwrite $OUT"; fi
command -v gzip >/dev/null || die "gzip is required"

mkdir -p "$OUT"
offset=$((FIT_OFFSET))
capacity=$((RECOVERY_SIZE - offset))

echo '== inputs =='
printf '  %-52s %10s\n' "$(basename "$KERNEL")" "$(stat -c%s "$KERNEL")"
printf '  %-52s %10s\n' "$(basename "$RAMDISK")" "$(stat -c%s "$RAMDISK")"
printf '  %-52s %10s\n' "$(basename "$DTB")" "$(stat -c%s "$DTB")"
printf '  FIT window: %s .. %s (%s bytes)\n' "$offset" "$RECOVERY_SIZE" "$capacity"

# The kernel is stored gzip-compressed inside the FIT, exactly like v17.  When
# KERNEL_GZ points at the blob extracted from the running payload, that exact
# byte sequence is reused, so the FIT differs from v17 only in its ramdisk.
if [ -n "${KERNEL_GZ:-}" ]; then
    [ -s "$KERNEL_GZ" ] || die "missing KERNEL_GZ: $KERNEL_GZ"
    cp -f "$KERNEL_GZ" "$WORK/Image.gz"
    gz_kernel=$(gzip -dc "$WORK/Image.gz" | sha256sum | cut -d' ' -f1)
    raw_kernel=$(sha256sum "$KERNEL" | cut -d' ' -f1)
    [ "$gz_kernel" = "$raw_kernel" ] ||
        die "KERNEL_GZ decompresses to $gz_kernel, not to $KERNEL ($raw_kernel)"
    echo "  kernel blob reused: $(sha256sum "$WORK/Image.gz" | cut -d' ' -f1)"
else
    gzip -n -c "$KERNEL" > "$WORK/Image.gz"
fi
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
  description = "$FIT_DESCRIPTION";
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
fit_size=$(stat -c%s "$WORK/fit.img")
[ "$fit_size" -le "$capacity" ] ||
    die "FIT is $fit_size bytes, does not fit the $capacity-byte window"

# Rebuild the image from its parts instead of patching in place: the first
# 32 MiB come verbatim from the verified payload (stock ANDROID! header +
# UEFI/ESP stage), then the new FIT, then zero padding.  Patching in place
# would leave the tail of the old FIT behind the new one.
head -c "$offset" "$RECOVERY_BASE" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"

head -c "$offset" "$RECOVERY_BASE" > "$WORK/head-base"
head -c "$offset" "$OUT/recovery-$PKG_NAME.img" > "$WORK/head-out"
cmp -s "$WORK/head-base" "$WORK/head-out" ||
    die 'the first 32 MiB changed; the stock header / UEFI stage must stay byte-identical'

cp -f "$VBMETA_BASE" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp -f "$KERNEL" "$OUT/Image-mrr-w29"
cp -f "$DTB" "$OUT/$(basename "$DTB")"
cp -f "$RAMDISK" "$OUT/$(basename "$RAMDISK")"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"
cp -f "$WORK/$PKG_NAME.its" "$OUT/fit-$PKG_NAME.its"

cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: Arch Linux ARM boot test, built from the flashed and verified v17 payload.

What changed versus v17-r2: the ramdisk only. Kernel, DTB, the stock ANDROID!
header and the UEFI/ESP stage in the first 32 MiB are byte-identical, so the
boot chain that already works is not part of this change.

  kernel    $(basename "$KERNEL")  $(sha256sum "$KERNEL" | cut -d' ' -f1)
  dtb       $(basename "$DTB")  $(sha256sum "$DTB" | cut -d' ' -f1)
  ramdisk   $(basename "$RAMDISK")  $(sha256sum "$RAMDISK" | cut -d' ' -f1)
  fit       $fit_size bytes at offset $offset

The ramdisk is the v17 one plus the Arch branch: /init gains a hook that calls
mrr-start-arch before the Alpine desktop subshell, and six helper scripts plus
etc/arch-image.conf are added. lib/modules/f2fs_mrr_userdata.ko is replaced by
the build matched to 7.2.0-g9814fb2a88ea-dirty.

Booting does NOT jump into Arch. The hook returns non-zero unless
/data/mrr-linux/arch-boot.cfg contains ARCH_BOOT=enabled, so after flashing the
device still boots the diagnostic shell exactly as before. Enable the gate from
that shell with: /bin/mrr-arch-boot enable

For a first boot test prefer: /bin/mrr-arch-boot enable-oneshot
That writes ARCH_BOOT_ONESHOT=1, and mrr-start-arch disarms the gate just before
handing PID 1 to switch_root.  A failed switch_root therefore cannot trap the
device in a boot loop: the next power cycle lands back on the diagnostic shell.

Rollback: reflash recovery-gravity-v17-hall-gyro.img (+ its vbmeta) from
out/gravity-v17-hall-gyro-r2.
${STATUS_EXTRA:-}
EOF

( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" \
    "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" \
    Image-mrr-w29 "$(basename "$DTB")" "$(basename "$RAMDISK")" > SHA256SUMS )

echo '== bundle =='
( cd "$OUT" && ls -la && echo && cat SHA256SUMS )
