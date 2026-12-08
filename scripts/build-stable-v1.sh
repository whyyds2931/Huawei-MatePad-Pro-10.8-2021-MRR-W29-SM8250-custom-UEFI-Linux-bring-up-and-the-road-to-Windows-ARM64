#!/usr/bin/env bash
# Assemble the conservative MRR-W29 stable v1 bundle. This script never flashes.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out/candidate-v54-usb-stable}"
BOOT_BASE="${BOOT_BASE:-$ROOT/out/candidate-v54-usb-stable}"
RADIO_FW="${RADIO_FW:-$ROOT/out/radio-audio/firmware}"
STOCK_BOOT="${STOCK_BOOT:-$ROOT/out/preflash-v2/boot.img}"
OUT="${STABLE_OUT:-$ROOT/out/stable-v1}" 
WORK="${STABLE_INITRAMFS_WORK:-/home/whyyds/mrr-stable-v1-initramfs}"
DTB="${DTB_PATH:-$ROOT/out/candidate-v54-usb-stable/sm8250-huawei-mrr-w29-gpu-only.dtb}"
RO_USERDATA_MODULE="${RO_USERDATA_MODULE:-$ROOT/out/f2fs_mrr_ro-r3.ko}"

for f in "$BASE/Image-mrr-w29" "$BASE/initramfs.img" \
         "$BASE/mrr_gt7382.ko" "$BOOT_BASE/boot-uefi-v2.img" \
         "$DTB" "$STOCK_BOOT" "$RO_USERDATA_MODULE" \
         "$RADIO_FW/ath11k/QCA6390/hw2.0/amss.bin" \
         "$RADIO_FW/ath11k/QCA6390/hw2.0/m3.bin" \
         "$RADIO_FW/ath11k/QCA6390/hw2.0/board-2.bin" \
         "$RADIO_FW/qca/htbtfw20.tlv" "$RADIO_FW/qca/mrr_htnv20.bin"; do
  [[ -s "$f" ]] || { echo "missing stable input: $f" >&2; exit 1; }
done
[[ "$(sha256sum "$BOOT_BASE/boot-uefi-v2.img" | awk '{print $1}')" == \
   9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a ]] || {
  echo 'unexpected UEFI boot hash' >&2; exit 1;
}

rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"
if xz -t "$BASE/initramfs.img" >/dev/null 2>&1; then
  (cd "$WORK" && xz -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
else
  (cd "$WORK" && gzip -dc "$BASE/initramfs.img" | cpio -idmu --quiet)
fi
# Keep the runtime desktop helpers in lock-step with the validated host
# scripts.  In particular, MRR's kernel may reject one ext4 read-only mount
# flag, so the image helper must include its progressive fallback retries.
cp -f "$ROOT/scripts/mount-desktop-image.sh" "$WORK/bin/mrr-mount-desktop"
cp -f "$ROOT/scripts/start-persistent-desktop.sh" "$WORK/bin/mrr-start-persistent"
cp -f "$ROOT/scripts/start-desktop-ram.sh" "$WORK/bin/mrr-start-desktop"
chmod 0755 "$WORK/bin/mrr-mount-desktop" "$WORK/bin/mrr-start-persistent" "$WORK/bin/mrr-start-desktop"
# Keep the diagnostic helper that mrr-start-touch invokes in the initramfs.
# Older v54 snapshots carried the startup script but omitted this static tool.
cp -f "$ROOT/bin/touch-display-test" "$WORK/bin/touch-display-test"
chmod 0755 "$WORK/bin/touch-display-test"
# The v54 profile is the stability baseline.  Its touch module must replace
# any module carried by an older initramfs snapshot; otherwise the payload
# can pass the file-level build but boot with an ABI-mismatched driver.
cp -f "$BASE/mrr_gt7382.ko" "$WORK/lib/modules/mrr_gt7382.ko"
# The RW userdata mount is intentionally attempted first.  If Huawei's F2FS
# state rejects that mount, the helper must have its read-only fallback module
# available; without it the initramfs drops to the shell before Xfce starts.
cp -f "$RO_USERDATA_MODULE" "$WORK/lib/modules/f2fs_mrr_ro.ko"
mkdir -p "$WORK/lib/firmware/ath11k/QCA6390/hw2.0" "$WORK/lib/firmware/qca"
cp -f "$RADIO_FW/ath11k/QCA6390/hw2.0/"{amss.bin,m3.bin,board-2.bin} \
  "$WORK/lib/firmware/ath11k/QCA6390/hw2.0/"
cp -f "$RADIO_FW/qca/"{htbtfw20.tlv,mrr_htnv20.bin} "$WORK/lib/firmware/qca/"

cp -f "$BASE/Image-mrr-w29" "$OUT/Image-mrr-w29"
cp -f "$BASE/mrr_gt7382.ko" "$OUT/mrr_gt7382.ko"
cp -f "$DTB" "$OUT/sm8250-huawei-mrr-w29-radios.dtb"
cp -f "$BOOT_BASE/boot-uefi-v2.img" "$OUT/boot-uefi-v2.img"
if [[ -s "$BASE/kernel.config" ]]; then
  cp -f "$BASE/kernel.config" "$OUT/kernel.config"
else
  cp -f "$BOOT_BASE/kernel.config" "$OUT/kernel.config"
fi
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"

export OUT DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb INITRD="$OUT/initramfs.img"
export KERNEL_COMPRESSION=gzip
bash "$ROOT/scripts/pack-esp.sh"

# Make the menu explicit: Linux is the default, Android/HarmonyOS is visible.
# The stock boot URI intentionally has no trailing slash; SimpleInit rejects it.
cat > "$OUT/simpleinit.uefi.conf" <<'EOF'
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
locates.stockboot.by_gpt_name = "boot"
locates.stockboot.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@esp:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
boot.current = "mrr-w29"
boot.default = "mrr-w29"
boot.timeout = 15
boot.configs.mrr-w29.mode = "linux"
boot.configs.mrr-w29.desc = "Linux Desktop (stable v1)"
boot.configs.mrr-w29.show = true
boot.configs.mrr-w29.enabled = true
boot.configs.mrr-w29.extra.kernel = "@esp:/linux/Image"
boot.configs.mrr-w29.extra.use_uefi = true
boot.configs.mrr-w29.extra.skip_kernel_fdt_cmdline = true
boot.configs.mrr-w29.extra.update_splash = false
boot.configs.mrr-w29.extra.initrd = "@esp:/linux/initrd.img"
boot.configs.mrr-w29.extra.dtb = "@esp:/linux/mrr-w29.dtb"
boot.configs.mrr-w29.extra.cmdline = "console=tty0 earlycon=efifb loglevel=4 log_buf_len=4M clk_ignore_unused pd_ignore_unused regulator_ignore_unused consoleblank=0 msm.separate_gpu_kms=1 usbcore.autosuspend=-1 panic=0"

# Experimental raw Android/HarmonyOS chainload entry. It is visible in the
# menu, but remains subject to AutoReturn/SimpleInit platform validation.
boot.configs.harmonyos.mode = "linux"
boot.configs.harmonyos.desc = "HarmonyOS / Android (experimental)"
boot.configs.harmonyos.show = true
boot.configs.harmonyos.enabled = true
boot.configs.harmonyos.extra.abootimg = "locate://block@stockboot"
boot.configs.harmonyos.extra.use_uefi = false
boot.configs.harmonyos.extra.load_custom_address = false
boot.configs.harmonyos.extra.pass_kernel_fdt_as_dtb = true
boot.configs.harmonyos.extra.skip_abootimg_cmdline = true
boot.configs.harmonyos.extra.skip_dtb_after_kernel = true
boot.configs.harmonyos.extra.skip_dtbo = true
boot.configs.harmonyos.extra.update_splash = false
boot.configs.harmonyos.extra.add_uefi_runtime = false

boot.configs.continue.mode = "exit"
boot.configs.continue.show = false
boot.configs.simple-init.mode = "simple-init"
boot.configs.simple-init.show = false
boot.uefi_bootmenu = false
EOF
mcopy -o -i "$OUT/mrr-w29-esp.img" "$OUT/simpleinit.uefi.conf" ::/simpleinit.uefi.conf
python3 "$ROOT/scripts/pack_patch.py" "$OUT/mrr-w29-esp.img" "$STOCK_BOOT" "$OUT/mrr-w29-patch-v1.img"
OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb INITRD="$OUT/initramfs.img" \
  bash "$ROOT/scripts/verify-payload.sh"
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-v1.img Image-mrr-w29 \
  initramfs.img sm8250-huawei-mrr-w29-radios.dtb > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<'EOF'
Stable v1 aggregate candidate (build only; not flashed).

Includes validated UEFI Linux boot and buttons, Xfce/touch layout, userdata
read-only fallback, persistent desktop image hooks, A650 baseline, battery
temperature, MRR Wi-Fi/Bluetooth firmware and USB ACM diagnostics.

The menu defaults to Linux for 15 seconds and exposes HarmonyOS/Android as an
experimental raw boot entry. Audio nodes are disabled; no unvalidated audio
driver is included. The package does not format userdata or modify HarmonyOS.
EOF
echo "stable v1 ready: $OUT"
