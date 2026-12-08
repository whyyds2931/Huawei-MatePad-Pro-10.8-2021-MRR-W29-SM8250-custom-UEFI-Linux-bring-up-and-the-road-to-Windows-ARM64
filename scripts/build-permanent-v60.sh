#!/usr/bin/env bash
# Build the permanent dual-boot v60 package without flashing a device.
# The boot partition remains UEFI; the verified stock Android boot image is
# stored as an ESP file and chainloaded by SimpleInit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/candidate-v59-gpu-card1}"
UEFI="${UEFI_BOOT:-$ROOT/out/stable-v1-no-auto-return-uefi/boot-uefi-v2.img}"
UEFI_FV_LIST="${UEFI_FV_LIST:-$ROOT/out/stable-v1-no-auto-return-uefi/FVMAIN.Fv.txt}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/preflash-v2/boot.img}"
OUT="${PERMANENT_OUT:-$ROOT/out/candidate-v60-permanent}"

for f in "$UEFI" "$UEFI_FV_LIST" "$BASE/Image-mrr-w29" \
         "$BASE/initramfs.img" "$BASE/kernel.config" "$BASE/mrr_gt7382.ko" \
         "$BASE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" "$STOCK_BOOT"; do
  [[ -s "$f" ]] || { echo "missing input: $f" >&2; exit 1; }
done
grep -qi '2F4B7C19-8D3A-4E6B-B152-90CA6D3E7704' "$UEFI_FV_LIST" || {
  echo 'error: selected UEFI lacks MrrButtonsDxe' >&2; exit 1;
}
if grep -qi 'DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906' "$UEFI_FV_LIST"; then
  echo 'error: selected UEFI still contains AutoReturnDxe' >&2; exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
for name in Image-mrr-w29 initramfs.img kernel.config mrr_gt7382.ko; do
  cp -f "$BASE/$name" "$OUT/$name"
done
cp -f "$UEFI" "$OUT/boot-uefi-v2.img"
cp -f "$UEFI_FV_LIST" "$OUT/FVMAIN.Fv.txt"
cp -f "$BASE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
  "$OUT/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb"

cat > "$OUT/simpleinit.uefi.conf" <<'EOF'
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@esp:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
boot.current = "harmonyos"
boot.default = "harmonyos"
boot.timeout = 15

boot.configs.harmonyos.mode = "linux"
boot.configs.harmonyos.desc = "HarmonyOS / Android"
boot.configs.harmonyos.show = true
boot.configs.harmonyos.enabled = true
boot.configs.harmonyos.extra.abootimg = "@esp:/stockboot.img"
boot.configs.harmonyos.extra.use_uefi = false
boot.configs.harmonyos.extra.load_custom_address = false
boot.configs.harmonyos.extra.pass_kernel_fdt_as_dtb = true
boot.configs.harmonyos.extra.skip_abootimg_cmdline = true
boot.configs.harmonyos.extra.skip_dtb_after_kernel = true
boot.configs.harmonyos.extra.skip_dtbo = true
boot.configs.harmonyos.extra.update_splash = false
boot.configs.harmonyos.extra.add_uefi_runtime = false

boot.configs.mrr-w29.mode = "linux"
boot.configs.mrr-w29.desc = "Linux Desktop (Adreno 650)"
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

export OUT DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb
export INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip ESP_SIZE_MB=160
export STOCK_BOOT
bash "$ROOT/scripts/pack-esp.sh"
mcopy -o -i "$OUT/mrr-w29-esp.img" "$OUT/simpleinit.uefi.conf" ::/simpleinit.uefi.conf
python3 "$ROOT/scripts/pack_patch_permanent.py" \
  "$OUT/mrr-w29-esp.img" "$STOCK_BOOT" "$OUT/mrr-w29-patch-v60.img"

export PERMANENT=1
export STOCK_SHA256="$(sha256sum "$STOCK_BOOT" | awk '{print $1}')"
bash "$ROOT/scripts/verify-payload.sh" "$OUT/mrr-w29-esp.img"
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v60.img \
  Image-mrr-w29 initramfs.img sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
  > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
Permanent v60 dual-boot candidate; build only, not flashed.

The boot partition contains UEFI without AutoReturnDxe. The patch partition
uses a 160 MiB FAT ESP and carries the verified stock HarmonyOS boot image as
/stockboot.img. SimpleInit chainloads that file with @esp:/stockboot.img.
The menu defaults to HarmonyOS after 15 seconds and exposes Linux Desktop.

Stock boot SHA256: $STOCK_SHA256
No userdata formatting or HarmonyOS partition writes are performed here.
EOF
echo "Permanent v60 ready: $OUT"
