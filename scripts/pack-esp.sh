#!/usr/bin/env bash
# Create the FAT ESP image consumed by SimpleInit on the patch partition.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

IMAGE="${1:-$OUT/mrr-w29-esp.img}"
INITRD="${INITRD:-$OUT/initramfs.img}"
KERNEL="$OUT/Image-mrr-w29"
DTB="$OUT/$DTB_NAME"
ESP_SIZE_MB="${ESP_SIZE_MB:-64}"
# Permanent dual-boot layout v3: the complete 96 MiB stock HarmonyOS boot
# image is carried inside the ESP as a file so SimpleInit can chainload it
# with abootimg = "@esp:/stockboot.img" while the boot partition keeps UEFI.
STOCK_BOOT="${STOCK_BOOT:-}"

die() { echo "error: $*" >&2; exit 1; }
for tool in mkfs.fat mcopy mmd; do command -v "$tool" >/dev/null || die "$tool is required (install dosfstools and mtools)"; done
[[ -s "$KERNEL" ]] || die "missing $KERNEL; build the kernel first"
[[ -s "$DTB" ]] || die "missing $DTB; build the kernel first"
[[ -s "$INITRD" ]] || die "missing $INITRD; set INITRD=/path/to/initramfs.img"
if [[ -n "$STOCK_BOOT" ]]; then
  [[ -s "$STOCK_BOOT" ]] || die "missing stock boot image: $STOCK_BOOT"
  [[ "$(stat -c %s "$STOCK_BOOT")" -eq 100663296 ]] || die "stock boot must be the complete 96 MiB partition readback"
fi

mkdir -p "$(dirname "$IMAGE")"
dd if=/dev/zero of="$IMAGE" bs=1M count="$ESP_SIZE_MB" status=none
mkfs.fat -F 32 -n MRR_ESP "$IMAGE" >/dev/null
mmd -i "$IMAGE" ::/linux
if [[ "${KERNEL_COMPRESSION:-none}" == gzip ]]; then
  gzip -n -9 -c "$KERNEL" > "$OUT/Image-mrr-w29.gz"
  mcopy -i "$IMAGE" "$OUT/Image-mrr-w29.gz" ::/linux/Image
elif [[ "${KERNEL_COMPRESSION:-none}" == none ]]; then
  mcopy -i "$IMAGE" "$KERNEL" ::/linux/Image
else
  die 'unsupported KERNEL_COMPRESSION'
fi
mcopy -i "$IMAGE" "$DTB" ::/linux/mrr-w29.dtb
mcopy -i "$IMAGE" "$INITRD" ::/linux/initrd.img
if [[ -n "$STOCK_BOOT" ]]; then
  mcopy -i "$IMAGE" "$STOCK_BOOT" ::/stockboot.img
fi
if [[ -n "${DESKTOP_HEAD:-}" ]]; then
  die 'patch-resident desktop prototype retired; do not build/flash candidate-v14'
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
if [[ -n "${SIMPLEINIT_CONF:-}" && -s "${SIMPLEINIT_CONF:-}" ]]; then
  cp "$SIMPLEINIT_CONF" "$tmp"
else
  cat >"$tmp" <<'EOF'
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@esp:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
boot.current = "mrr-w29"
boot.default = "mrr-w29"
boot.timeout = 0
boot.configs.mrr-w29.mode = "linux"
boot.configs.mrr-w29.desc = "MRR-W29 Linux bring-up"
boot.configs.mrr-w29.show = true
boot.configs.mrr-w29.enabled = true
boot.configs.mrr-w29.extra.kernel = "@esp:/linux/Image"
boot.configs.mrr-w29.extra.use_uefi = true
boot.configs.mrr-w29.extra.skip_kernel_fdt_cmdline = true
# The board DTB already reserves the display allocation. SimpleInit otherwise
# adds another overlapping /reserved-memory/splash_region node.
boot.configs.mrr-w29.extra.update_splash = false
boot.configs.mrr-w29.extra.initrd = "@esp:/linux/initrd.img"
boot.configs.mrr-w29.extra.dtb = "@esp:/linux/mrr-w29.dtb"
# Diagnostic firmware framebuffer: the panel driver is disabled, so no Linux
# consumer currently holds all display resources. Preserve bootloader votes
# during this experiment; these options are not a final power-management fix.
boot.configs.mrr-w29.extra.cmdline = "console=tty0 earlycon=efifb loglevel=4 log_buf_len=4M clk_ignore_unused pd_ignore_unused regulator_ignore_unused consoleblank=0 panic=0"
EOF
fi
mcopy -i "$IMAGE" "$tmp" ::/simpleinit.uefi.conf
echo "ESP ready: $IMAGE ($(du -h "$IMAGE" | cut -f1))"
