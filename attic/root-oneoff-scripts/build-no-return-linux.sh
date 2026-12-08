#!/usr/bin/env bash
# Build a Linux-only UEFI image with no AutoReturnDxe and no Android
# chainload entry.  Returning to HarmonyOS is done from Linux by
# /bin/mrr-return-harmonyos --direct, which restores the verified stock boot
# and lets Huawei ABL perform the normal handoff.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/stable-v1}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/preflash-v2/boot.img}"
OUT="${NO_RETURN_OUT:-$ROOT/out/no-return-linux}"

for file in Image-mrr-w29 initramfs.img kernel.config mrr_gt7382.ko \
            sm8250-huawei-mrr-w29-radios.dtb; do
  [[ -s "$BASE/$file" ]] || { echo "missing stable input: $BASE/$file" >&2; exit 1; }
done
[[ "$(stat -c %s "$STOCK_BOOT")" -eq $((96 * 1024 * 1024)) ]] || {
  echo 'stock boot must be the complete 96 MiB readback' >&2; exit 1;
}

rm -rf "$OUT"
mkdir -p "$OUT"
for file in Image-mrr-w29 initramfs.img kernel.config mrr_gt7382.ko \
            sm8250-huawei-mrr-w29-radios.dtb; do
  cp -f "$BASE/$file" "$OUT/$file"
done

NO_RETURN_OUT="$OUT" bash "$ROOT/scripts/refresh-no-return-initramfs.sh"

cat >"$OUT/simpleinit.uefi.conf" <<'EOF'
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@esp:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
boot.current = "mrr-w29"
boot.default = "mrr-w29"
boot.timeout = 10

# This is an explicit action, not an Android-kernel chainload.  SimpleInit
# starts the FV application only when the user selects it; the application
# restores stockboot.img to the GPT boot partition and resets into Huawei ABL.
boot.configs.harmonyos.mode = "efi"
boot.configs.harmonyos.desc = "HarmonyOS (Huawei ABL)"
boot.configs.harmonyos.show = true
boot.configs.harmonyos.enabled = true
boot.configs.harmonyos.extra.efi_fv_guid = "6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1"

boot.configs.mrr-w29.mode = "linux"
boot.configs.mrr-w29.desc = "Linux Desktop (no-return)"
boot.configs.mrr-w29.show = true
boot.configs.mrr-w29.enabled = true
boot.configs.mrr-w29.extra.kernel = "@esp:/linux/Image"
boot.configs.mrr-w29.extra.use_uefi = true
boot.configs.mrr-w29.extra.skip_kernel_fdt_cmdline = true
boot.configs.mrr-w29.extra.update_splash = false
boot.configs.mrr-w29.extra.initrd = "@esp:/linux/initrd.img"
boot.configs.mrr-w29.extra.dtb = "@esp:/linux/mrr-w29.dtb"
boot.configs.mrr-w29.extra.cmdline = "console=tty0 earlycon=efifb loglevel=4 log_buf_len=4M clk_ignore_unused pd_ignore_unused regulator_ignore_unused consoleblank=0 msm.separate_gpu_kms=1 usbcore.autosuspend=-1 panic=0"
boot.configs.continue.mode = "exit"
boot.configs.continue.show = false
boot.configs.simple-init.mode = "simple-init"
boot.configs.simple-init.show = false
boot.uefi_bootmenu = false
EOF

OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb \
  INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip ESP_SIZE_MB=160 \
  STOCK_BOOT="$STOCK_BOOT" SIMPLEINIT_CONF="$OUT/simpleinit.uefi.conf" \
  bash "$ROOT/scripts/pack-esp.sh" "$OUT/mrr-w29-esp.img"

OUT="$OUT" UEFI_CLEAN_BUILD=1 bash "$ROOT/scripts/build_uefi.sh" "$STOCK_BOOT"

python3 "$ROOT/scripts/pack_patch_permanent.py" \
  "$OUT/mrr-w29-esp.img" "$STOCK_BOOT" "$OUT/mrr-w29-patch.img"

# SimpleInit scans every volume. Mirror the Linux-only selection in reserved1
# so an old HarmonyOS/continue config cannot win on the next reboot.
bash "$ROOT/scripts/build-no-return-reserved1.sh" "$OUT/reserved1-no-return.img"

OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb \
  INITRD="$OUT/initramfs.img" ESP_SIZE_MB=160 PERMANENT=0 \
  bash "$ROOT/scripts/verify-payload.sh" "$OUT/mrr-w29-esp.img"

(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch.img \
  reserved1-no-return.img mrr-w29-esp.img Image-mrr-w29 initramfs.img \
  sm8250-huawei-mrr-w29-radios.dtb > SHA256SUMS)
cat >"$OUT/STATUS.txt" <<EOF
Linux-only no-return UEFI candidate; build only, not flashed.

AutoReturnDxe is removed from the DSC, Apriori list and firmware volume.
The ESP contains Linux plus a verified stockboot.img.  The visible HarmonyOS
entry is an explicit FV UEFI application: it restores stockboot.img to the
GPT boot partition, verifies every block, and resets so Huawei ABL performs
the normal vendor handoff.  It is never run automatically.  From Linux,
/bin/mrr-return-harmonyos --direct remains available as a recovery path.
reserved1-no-return.img mirrors the selection config to prevent stale
multi-volume SimpleInit state from taking over.

Stock boot SHA256: $(sha256sum "$STOCK_BOOT" | awk '{print $1}')
EOF
echo "No-return Linux candidate ready: $OUT"
