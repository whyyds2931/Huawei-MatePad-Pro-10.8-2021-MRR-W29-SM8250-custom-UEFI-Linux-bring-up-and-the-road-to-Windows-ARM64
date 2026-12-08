#!/usr/bin/env bash
# Build the independent gravity-v1 profile.  This script never flashes or
# overwrites v102; it creates a new kernel output, DTB and recovery image.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

BASE="${BASE:-$ROOT/out/v102-speaker-fixed}"
OUT_GRAVITY="${OUT_GRAVITY:-$ROOT/out/gravity-v1}"
KBUILD_GRAVITY="${KBUILD_GRAVITY:-$ROOT/out/kernel-gravity-v1}"
DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb
WORK="$(mktemp -d "${TMPDIR:-/tmp}/mrr-gravity-v1.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

die() { echo "error: $*" >&2; exit 1; }
[[ -s "$BASE/work/Image-v102.gz" ]] || die "v102 kernel baseline missing"
[[ -s "$BASE/work/initramfs-v102.img" ]] || die "v102 initramfs baseline missing"
[[ -s "$BASE/recovery-v102-speaker-fixed.img" ]] || die "v102 recovery baseline missing"
command -v cpio >/dev/null || die "cpio is required"
command -v gzip >/dev/null || die "gzip is required"
command -v mkimage >/dev/null || MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
[[ -x "$MKIMAGE" ]] || die "mkimage missing: $MKIMAGE"

mkdir -p "$OUT_GRAVITY"
if [[ ! -f "$KBUILD_GRAVITY/.config" ]]; then
  BASE_CONFIG="${BASE_CONFIG:-${BASE_KBUILD_OUTPUT:-${HOME:-/home/whyyds}/matepad-linux-build}/.config}"
  if [[ -s "$BASE_CONFIG" ]]; then
    mkdir -p "$KBUILD_GRAVITY"
    cp -f "$BASE_CONFIG" "$KBUILD_GRAVITY/.config"
    echo "==> seeded gravity config from $BASE_CONFIG"
  fi
fi
echo "==> building gravity-v1 Image + DTB in $KBUILD_GRAVITY"
OUT="$OUT_GRAVITY" KBUILD_OUTPUT="$KBUILD_GRAVITY" DTB_NAME="$DTB_NAME" \
  FEATURE_FRAGMENT=gravity-v1.fragment REQUIRE_TFA989X=0 SKIP_EXTRA_MODULES=1 \
  bash "$ROOT/scripts/build_kernel.sh"

command -v "${CROSS_COMPILE}gcc" >/dev/null || die "AArch64 cross compiler required"
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  "$ROOT/scripts/mrr-ssc-gravity.c" \
  -o "$WORK/mrr-ssc-gravity"
gzip -n -c "$OUT_GRAVITY/Image-mrr-w29" > "$WORK/Image-gravity-v1.gz"

mkdir -p "$WORK/root"
gzip -dc "$BASE/work/initramfs-v102.img" | \
  (cd "$WORK/root" && cpio -idmu --no-absolute-filenames >/dev/null 2>&1)
install -m 0755 "$WORK/mrr-ssc-gravity" "$WORK/root/bin/mrr-ssc-gravity"
install -m 0755 "$ROOT/scripts/start-mrr-ssc-gravity.sh" "$WORK/root/bin/start-mrr-ssc-gravity"

# Start only the new SSC client.  The v102 audio module order and test hooks
# remain byte-for-byte inherited from the baseline initramfs.
sed -i '/mrr-start-touch/a /bin/start-mrr-ssc-gravity > /run/mrr-ssc-start.txt 2>&1 &' \
  "$WORK/root/init"
(cd "$WORK/root" && find . -print0 | cpio --null -o -H newc --owner=0:0 2>/dev/null | gzip -9 > "$WORK/initramfs-gravity-v1.img")

cat > "$WORK/linux-gravity-v1.its" <<EOF
/dts-v1/;
/ {
  description = "MRR-W29 gravity-v1 (v102 audio baseline)";
  #address-cells = <1>;
  images {
    kernel { data = /incbin/("$WORK/Image-gravity-v1.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
    ramdisk { data = /incbin/("$WORK/initramfs-gravity-v1.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
    fdt { data = /incbin/("$OUT_GRAVITY/$DTB_NAME"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
  };
  configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/linux-gravity-v1.its" "$WORK/linux-gravity-v1.fit" >/dev/null

cp -f "$BASE/recovery-v102-speaker-fixed.img" "$OUT_GRAVITY/recovery-gravity-v1.img"
dd if="$WORK/linux-gravity-v1.fit" of="$OUT_GRAVITY/recovery-gravity-v1.img" \
  bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-v102-speaker-fixed-unlocked.img" \
  "$OUT_GRAVITY/recovery_vbmeta-gravity-v1-unlocked.img"
cp -f "$WORK/initramfs-gravity-v1.img" "$OUT_GRAVITY/"
sha256sum "$OUT_GRAVITY/recovery-gravity-v1.img" \
  "$OUT_GRAVITY/recovery_vbmeta-gravity-v1-unlocked.img" \
  "$OUT_GRAVITY/$DTB_NAME" "$OUT_GRAVITY/initramfs-gravity-v1.img" \
  "$OUT_GRAVITY/Image-mrr-w29" > "$OUT_GRAVITY/SHA256SUMS"
cat > "$OUT_GRAVITY/STATUS.txt" <<EOF
gravity-v1 is an independent, not-yet-flashed build.
Audio baseline: v102 (kernel Image and validated Primary-TDM/microphone tree).
Added: SLPI IPCRTR child, stock msm-ssc-sensors declaration, static
mrr-ssc-gravity SSC/QMI client, and uinput CONFIG_INPUT_UINPUT.
No TDM, SmartPA, WCD, q6routing or microphone parameters were changed.
EOF
echo "gravity-v1 artifacts: $OUT_GRAVITY"
