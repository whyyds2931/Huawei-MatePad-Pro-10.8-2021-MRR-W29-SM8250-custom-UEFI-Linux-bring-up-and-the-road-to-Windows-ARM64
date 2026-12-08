#!/usr/bin/env bash
# Build stable-v1 with the permanent dual-boot menu (v3 patch layout).
#
# Design: AutoReturnDxe is completely removed from the UEFI build (DSC
# components and apriori list). The boot partition permanently holds the
# UEFI payload, so the SimpleInit menu appears on every power-on. HarmonyOS
# is the primary system: the menu defaults to it after a 15s timeout and
# chainloads it from @esp:/stockboot.img (the complete 96 MiB stock boot
# image carried inside the 160 MiB ESP). Returning to HarmonyOS from Linux
# is a plain reboot (menu timeout) or an explicit dd via
# mrr-return-harmonyos --direct. Nothing ever rewrites the boot partition
# behind the user's back.
#
# Run inside WSL from the repository root: bash build-stable-v1-permanent.sh
set -euo pipefail
cd /mnt/h/matepad-linux

STABLE=/mnt/h/matepad-linux/out/stable-v1
STOCK_BOOT=/mnt/h/matepad-linux/out/preflash-v2/boot.img
OUT=/mnt/h/matepad-linux/out/stable-v1-permanent
WORK="${PERMANENT_INITRAMFS_WORK:-/tmp/mrr-permanent-initramfs.$$}"

for f in "$STABLE/Image-mrr-w29" "$STABLE/initramfs.img" \
         "$STABLE/mrr_gt7382.ko" "$STABLE/kernel.config" \
         "$STABLE/sm8250-huawei-mrr-w29-radios.dtb" "$STOCK_BOOT"; do
  [[ -s "$f" ]] || { echo "missing input: $f" >&2; exit 1; }
done
[[ "$(stat -c %s "$STOCK_BOOT")" -eq 100663296 ]] || {
  echo 'stock boot must be the complete 96 MiB partition readback' >&2; exit 1;
}

echo "=== Step 0: Copy stable-v1 base components ==="
rm -rf "$OUT" "$WORK"
mkdir -p "$OUT" "$WORK"
for f in Image-mrr-w29 mrr_gt7382.ko kernel.config \
         sm8250-huawei-mrr-w29-radios.dtb; do
  cp -f "$STABLE/$f" "$OUT/$f"
done

echo "=== Step 1: Refresh initramfs with permanent helpers ==="
# Replace the three boot-flow helpers inside the verified stable-v1
# initramfs; everything else (touch, backlight, desktop mounts, firmware)
# is reused unchanged.
(cd "$WORK" && gzip -dc "$STABLE/initramfs.img" | cpio -idmu --quiet)
[[ -x "$WORK/bin/mrr-diag-loop" ]] || { echo 'initramfs lacks mrr-diag-loop' >&2; exit 1; }
source /mnt/h/matepad-linux/scripts/env.sh
command -v "${CROSS_COMPILE}gcc" >/dev/null || { echo 'AArch64 cross compiler required' >&2; exit 1; }
"${CROSS_COMPILE}gcc" -static -Os -s -Wall -Wextra -Werror \
  scripts/diag-loop.c -o "$WORK/bin/mrr-diag-loop"
cp -f scripts/return-harmonyos.sh "$WORK/bin/mrr-return-harmonyos"
cp -f scripts/initramfs-save-diag.sh "$WORK/bin/mrr-save-diag"
chmod 0755 "$WORK/bin/mrr-return-harmonyos" "$WORK/bin/mrr-save-diag"
(cd "$WORK" && find . -print0 | sort -z | cpio --null -o --format=newc) | gzip -n -9 > "$OUT/initramfs.img"
rm -rf "$WORK"

echo "=== Step 2: Write the permanent SimpleInit configuration ==="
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

# HarmonyOS is the primary system. The boot partition permanently holds the
# UEFI payload, so the stock image is chainloaded from the ESP file instead
# of the boot partition.
boot.configs.harmonyos.mode = "linux"
boot.configs.harmonyos.desc = "HarmonyOS (primary system)"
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

# Linux desktop is the manual secondary option.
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

boot.configs.continue.mode = "exit"
boot.configs.continue.show = false
boot.configs.simple-init.mode = "simple-init"
boot.configs.simple-init.show = false
boot.uefi_bootmenu = false
EOF

echo "=== Step 3: Pack the 160 MiB ESP with stockboot.img ==="
OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb \
  INITRD="$OUT/initramfs.img" KERNEL_COMPRESSION=gzip \
  ESP_SIZE_MB=160 STOCK_BOOT="$STOCK_BOOT" \
  SIMPLEINIT_CONF="$OUT/simpleinit.uefi.conf" \
  bash scripts/pack-esp.sh "$OUT/mrr-w29-esp.img"

echo "=== Step 4: Build the UEFI without AutoReturnDxe ==="
OUT="$OUT" bash scripts/build_uefi.sh "$STOCK_BOOT"

echo "=== Step 5: Pack the v3 permanent patch ==="
python3 scripts/pack_patch_permanent.py "$OUT/mrr-w29-esp.img" "$STOCK_BOOT" \
  "$OUT/mrr-w29-patch-permanent.img"

echo "=== Step 6: Offline payload verification ==="
OUT="$OUT" DTB_NAME=sm8250-huawei-mrr-w29-radios.dtb \
  INITRD="$OUT/initramfs.img" ESP_SIZE_MB=160 PERMANENT=1 \
  bash scripts/verify-payload.sh "$OUT/mrr-w29-esp.img"

echo "=== Step 7: Record SHA-256 and status ==="
(cd "$OUT" && sha256sum boot-uefi-v2.img mrr-w29-patch-permanent.img \
  mrr-w29-esp.img Image-mrr-w29 initramfs.img \
  sm8250-huawei-mrr-w29-radios.dtb > SHA256SUMS)
cat "$OUT/SHA256SUMS"

cat > "$OUT/STATUS.txt" <<'EOF'
Stable v1 permanent dual-boot candidate (build only; not flashed).

AutoReturnDxe is completely removed from the UEFI build (DSC components and
apriori list); the boot partition permanently holds the UEFI payload and the
SimpleInit menu appears on every power-on. HarmonyOS is the primary system:
the menu defaults to it after 15 seconds and chainloads it from
@esp:/stockboot.img inside the 160 MiB ESP (patch layout v3). Linux is a
manual menu option. Nothing rewrites the boot partition automatically;
returning to HarmonyOS from Linux is a plain reboot (menu timeout) or
"mrr-return-harmonyos --direct" (dd the verified stock image into the boot
partition, then reboot without the menu).

WARNING: This is a new build that has not been hardware-validated. The
AutoReturn-removal path previously crashed SimpleInit when the driver was
made a no-op (v19/v20) or skipped boot writes (v20); removing the module
entirely is a different mechanism but still requires hardware validation.
If the device fails to boot, recover with the known-good v18/stable-v1 pair
via fastboot or EDL.
EOF

echo "=== Done: permanent dual-boot candidate ready: $OUT ==="
echo "Flash commands (fastboot):"
echo "  fastboot flash boot $OUT/boot-uefi-v2.img"
echo "  fastboot flash patch $OUT/mrr-w29-patch-permanent.img"
