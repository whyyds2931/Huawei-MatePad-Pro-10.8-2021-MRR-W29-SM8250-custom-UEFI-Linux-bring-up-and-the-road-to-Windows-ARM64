#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_NAME="${PKG_NAME:-arch-disp-v23-audio3}"
OUT="$ROOT/out/$PKG_NAME"
BASE="$ROOT/out/arch-flash-arch-disp-v23-audio2"
DTB="${DTB:-$ROOT/.scratch/v23-audio3.dtb}"
MKIMAGE="$ROOT/build/u-boot-2026.10/tools/mkimage"
RECOVERY_SIZE=100663296
FIT_OFFSET=33554432
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
[ ! -e "$OUT" ] || { echo "error: $OUT exists" >&2; exit 1; }
for f in "$BASE/recovery-v23-audio2.img" "$BASE/recovery_vbmeta-v23-audio2-unlocked.img" \
         "$BASE/Image-mrr-w29" "$BASE/initramfs-v23-audio2.img" "$DTB" "$MKIMAGE"; do
  [ -s "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done
mkdir -p "$OUT"
gzip -n -c "$BASE/Image-mrr-w29" > "$WORK/Image.gz"
cat > "$WORK/$PKG_NAME.its" <<EOF
/dts-v1/;
/ {
 description = "MRR-W29 $PKG_NAME (KTZ8866 GPIO isolation)";
 #address-cells = <1>;
 images {
  kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
  ramdisk { data = /incbin/("$BASE/initramfs-v23-audio2.img"); type = "ramdisk"; arch = "arm64"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
  fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
 };
 configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/$PKG_NAME.its" "$WORK/fit.img" >/dev/null
fit_size=$(stat -c%s "$WORK/fit.img")
[ "$fit_size" -le $((RECOVERY_SIZE-FIT_OFFSET)) ] || { echo 'error: FIT too large' >&2; exit 1; }
head -c "$FIT_OFFSET" "$BASE/recovery-v23-audio2.img" > "$OUT/recovery-$PKG_NAME.img"
cat "$WORK/fit.img" >> "$OUT/recovery-$PKG_NAME.img"
truncate -s "$RECOVERY_SIZE" "$OUT/recovery-$PKG_NAME.img"
cp -f "$BASE/recovery_vbmeta-v23-audio2-unlocked.img" "$OUT/recovery_vbmeta-$PKG_NAME-unlocked.img"
cp -f "$BASE/Image-mrr-w29" "$OUT/"
cp -f "$BASE/initramfs-v23-audio2.img" "$OUT/"
cp -f "$DTB" "$OUT/$PKG_NAME.dtb"
cp -f "$WORK/fit.img" "$OUT/fit-$PKG_NAME.img"
( cd "$OUT" && sha256sum "recovery-$PKG_NAME.img" "recovery_vbmeta-$PKG_NAME-unlocked.img" "fit-$PKG_NAME.img" Image-mrr-w29 initramfs-v23-audio2.img "$PKG_NAME.dtb" > SHA256SUMS )
cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: v23-audio2 payload with a minimal DTB patch.
The KTZ8866 enable GPIO now carries the stock MRR DTB pull-up flag (GPIO_PULL_UP,
flag 0x10), restoring the regulator/backlight chip's I2C response.
FIT size: $fit_size bytes at offset $FIT_OFFSET
DTB SHA256: $(sha256sum "$DTB" | cut -d' ' -f1)
Rollback: out/arch-flash-arch-disp-v22-pullup2/
EOF
cat "$OUT/STATUS.txt"
cat "$OUT/SHA256SUMS"
