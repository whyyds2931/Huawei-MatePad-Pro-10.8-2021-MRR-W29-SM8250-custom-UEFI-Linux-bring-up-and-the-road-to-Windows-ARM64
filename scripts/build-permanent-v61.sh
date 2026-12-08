#!/usr/bin/env bash
# Assemble the permanent dual-boot package with the actually rebuilt
# no-AutoReturnDxe UEFI image.  v60 accidentally copied the v59/v18 boot
# image, which still contained AutoReturnDxe and therefore did not match the
# v3 (160 MiB ESP) patch layout.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/candidate-v60-permanent}"
UEFI="${UEFI_BOOT:-$ROOT/out/stable-v1-no-auto-return-uefi/boot-uefi-v2.img}"
FV_LIST="${UEFI_FV_LIST:-$ROOT/out/stable-v1-no-auto-return-uefi/FVMAIN.Fv.txt}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/preflash-v2/boot.img}"
OUT="${PERMANENT_OUT:-$ROOT/out/candidate-v61-permanent}"

die() { echo "error: $*" >&2; exit 1; }
for f in "$BASE/mrr-w29-esp.img" "$BASE/Image-mrr-w29" \
         "$BASE/initramfs.img" "$BASE/kernel.config" "$BASE/mrr_gt7382.ko" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
         "$UEFI" "$FV_LIST" "$STOCK_BOOT"; do
  [[ -s "$f" ]] || die "missing input: $f"
done

[[ "$(stat -c %s "$BASE/mrr-w29-esp.img")" -eq $((160 * 1024 * 1024)) ]] \
  || die 'base ESP must be the 160 MiB v3 image'
[[ "$(stat -c %s "$STOCK_BOOT")" -eq $((96 * 1024 * 1024)) ]] \
  || die 'stock boot must be the complete 96 MiB readback'
grep -qi '2F4B7C19-8D3A-4E6B-B152-90CA6D3E7704' "$FV_LIST" \
  || die 'UEFI FV does not contain MrrButtonsDxe'
if grep -qi 'DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906' "$FV_LIST"; then
  die 'selected UEFI still contains AutoReturnDxe'
fi

rm -rf "$OUT"
mkdir -p "$OUT"
for name in Image-mrr-w29 initramfs.img kernel.config mrr_gt7382.ko \
            sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb; do
  cp -f "$BASE/$name" "$OUT/$name"
done
cp -f "$BASE/mrr-w29-esp.img" "$OUT/mrr-w29-esp.img"
cp -f "$UEFI" "$OUT/boot-uefi-v2.img"
cp -f "$FV_LIST" "$OUT/FVMAIN.Fv.txt"

python3 "$ROOT/scripts/pack_patch_permanent.py" \
  "$OUT/mrr-w29-esp.img" "$STOCK_BOOT" "$OUT/mrr-w29-patch-v61.img"

OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
  INITRD="$OUT/initramfs.img" ESP_SIZE_MB=160 PERMANENT=1 \
  STOCK_SHA256="$(sha256sum "$STOCK_BOOT" | awk '{print $1}')" \
  bash "$ROOT/scripts/verify-payload.sh" "$OUT/mrr-w29-esp.img"

(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v61.img \
  mrr-w29-esp.img Image-mrr-w29 initramfs.img \
  sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
Permanent v61 dual-boot candidate; build only, not flashed.

This package uses the rebuilt UEFI from stable-v1-no-auto-return-uefi. Its FV
contains MrrButtonsDxe and excludes AutoReturnDxe. The 160 MiB FAT32 ESP and
v3 patch carry the verified stock HarmonyOS boot as /stockboot.img; the boot
partition remains UEFI permanently. No userdata/system/HarmonyOS partition was
modified while assembling this package.

Stock boot SHA256: $(sha256sum "$STOCK_BOOT" | awk '{print $1}')
EOF
echo "Permanent v61 ready: $OUT"
cat "$OUT/SHA256SUMS"
