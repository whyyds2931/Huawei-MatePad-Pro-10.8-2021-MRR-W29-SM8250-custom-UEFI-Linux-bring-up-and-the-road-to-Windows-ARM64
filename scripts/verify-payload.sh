#!/usr/bin/env bash
# Offline preflight for the ESP payload. This never writes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
ESP="${1:-$OUT/mrr-w29-esp.img}"
# v2 layout keeps a 64 MiB ESP; the permanent v3 layout uses 160 MiB and
# carries the stock HarmonyOS boot image as /stockboot.img inside the FAT.
ESP_SIZE_MB="${ESP_SIZE_MB:-64}"
ESP_EXPECTED_BYTES=$((ESP_SIZE_MB * 1024 * 1024))
die() { echo "error: $*" >&2; exit 1; }
[[ -s "$ESP" ]] || die "missing ESP image: $ESP"
[[ "$(stat -c %s "$ESP")" -eq "$ESP_EXPECTED_BYTES" ]] || die "ESP must be exactly $ESP_SIZE_MB MiB"
command -v mdir >/dev/null || die "mtools is required"
mdir -i "$ESP" ::/linux >/dev/null || die "ESP filesystem is unreadable"
for path in ::/linux/Image ::/linux/mrr-w29.dtb ::/linux/initrd.img ::/simpleinit.uefi.conf; do
  mdir -i "$ESP" "$path" >/dev/null 2>&1 || die "missing $path"
done
for tool in mcopy fdtget cmp python3; do command -v "$tool" >/dev/null || die "$tool is required"; done
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mcopy -i "$ESP" ::/linux/Image "$work/Image"
mcopy -i "$ESP" ::/linux/mrr-w29.dtb "$work/board.dtb"
mcopy -i "$ESP" ::/linux/initrd.img "$work/initrd.img"
mcopy -i "$ESP" ::/simpleinit.uefi.conf "$work/boot.conf"
if [[ "$(od -An -tx1 -N2 "$work/Image" | tr -d ' \n')" == 1f8b ]]; then
  gzip -dc "$work/Image" > "$work/Image.raw" || die 'invalid compressed kernel'
  mv "$work/Image.raw" "$work/Image"
fi
cmp "$OUT/Image-mrr-w29" "$work/Image" || die "ESP contains a stale/different kernel"
cmp "$OUT/$DTB_NAME" "$work/board.dtb" || die "ESP contains a stale/different DTB"
cmp "${INITRD:-$OUT/initramfs.img}" "$work/initrd.img" || die "ESP contains a stale/different initramfs"
[[ "$(fdtget -t u "$work/board.dtb" /chosen/framebuffer@9c000000 width)" == 1600 ]] || die "wrong framebuffer width"
[[ "$(fdtget -t u "$work/board.dtb" /chosen/framebuffer@9c000000 height)" == 2560 ]] || die "wrong framebuffer height"
[[ "$(fdtget -t u "$work/board.dtb" /chosen/framebuffer@9c000000 stride)" == 6400 ]] || die "wrong framebuffer stride"
[[ "$(fdtget -t s "$work/board.dtb" /soc@0/geniqup@ac0000/i2c@a94000/touchscreen@5d status)" == disabled ]] || die "incompatible generic touch node must remain disabled"

# Hardware-LUT CPUfreq test: retain firmware votes and start at minimum rate.
grep -qx 'CONFIG_CPU_FREQ_DEFAULT_GOV_POWERSAVE=y' "$OUT/kernel.config" || die "CPUfreq test must start with powersave"
for cpu in 0 100 200 300 400 500 600 700; do
  props=$(fdtget -p "$work/board.dtb" "/cpus/cpu@$cpu") || die "missing CPU node"
  if printf '%s\n' "$props" | grep -Eq '^(interconnects|operating-points-v2)$'; then
    die "CPU node still depends on disabled ICC or DT OPPs"
  fi
done
[[ "$(fdtget -t x "$work/board.dtb" /soc@0/spmi@c440000/pmic@2/adc@3100/channel@2a reg)" == 2a ]] || die "incorrect battery ADC channel"
[[ "$(fdtget -t u "$work/board.dtb" /soc@0/spmi@c440000/pmic@2/adc@3100/channel@2a qcom,lut-index)" == 1 ]] || die "incorrect battery thermistor curve"
mkdir "$work/root"
(cd "$work/root" && gzip -dc "$work/initrd.img" | cpio -id --quiet)
sh -n "$work/root/init"
sh -n "$work/root/bin/mrr-start-touch"
cmp "$OUT/mrr_gt7382.ko" "$work/root/lib/modules/mrr_gt7382.ko" || die "stale touch module in initramfs"
cmp "$ROOT/scripts/initramfs-start-touch.sh" "$work/root/bin/mrr-start-touch" || die "stale touch startup helper"
[[ -x "$work/root/bin/mrr-start-touch" && -x "$work/root/bin/touch-display-test" ]] || die "missing executable touch helpers"
grep -q 'panic=0"' "$work/boot.conf" || die "panic must preserve the error screen"
grep -q '^boot.configs.mrr-w29.extra.skip_kernel_fdt_cmdline = true$' "$work/boot.conf" || die "must not append Android console/earlycon parameters"
grep -q '^boot.configs.mrr-w29.extra.update_splash = false$' "$work/boot.conf" || die "must not add an overlapping splash reservation"
if [[ "${PERMANENT:-0}" == 1 ]]; then
  # Permanent dual-boot gate.  The safe MRR-W29 build uses an explicit FV
  # action to restore stock boot and reset into Huawei ABL; older packages
  # used the unsupported SimpleInit Android-kernel chainload.
  mdir -i "$ESP" ::/stockboot.img >/dev/null 2>&1 || die "missing ::/stockboot.img"
  mcopy -i "$ESP" ::/stockboot.img "$work/stockboot.img"
  [[ "$(sha256sum "$work/stockboot.img" | awk '{print $1}')" == \
     "${STOCK_SHA256:-fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53}" ]] \
     || die "stock boot image hash mismatch"
  if grep -q '^boot.configs.harmonyos.extra.efi_fv_guid = ' "$work/boot.conf"; then
    grep -q '^boot.configs.harmonyos.mode = "efi"$' "$work/boot.conf" \
      || die "HarmonyOS action must use the UEFI application mode"
    grep -q '6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1' "$work/boot.conf" \
      || die "HarmonyOS UEFI application GUID mismatch"
  else
    grep -q '^boot.default = "harmonyos"$' "$work/boot.conf" || die "HarmonyOS must be the default entry"
    grep -q '^boot.configs.harmonyos.extra.abootimg = "@esp:/stockboot.img"$' "$work/boot.conf" \
      || die "legacy permanent build must chainload HarmonyOS from the ESP file"
    if grep -q 'locate://block@stockboot' "$work/boot.conf"; then
      die "permanent build must not chainload from the boot partition"
    fi
  fi
fi
[[ "$(fdtget -t s "$work/board.dtb" /soc@0/usb@a6f8800/usb@a600000 dr_mode)" == peripheral ]] || die "diagnostic USB must use peripheral mode"
[[ "$(fdtget -t s "$work/board.dtb" /soc@0/usb@a6f8800/usb@a600000 phy-names)" == usb2-phy ]] || die "diagnostic USB must use only USB2 PHY"
fdtget "$work/board.dtb" /soc@0/usb@a6f8800 qcom,select-utmi-as-pipe-clk >/dev/null || die "USB2-only profile requires UTMI instead of the absent PIPE clock"
python3 - "$work/Image" "$work/boot.conf" <<'PY'
import json, struct, sys
from pathlib import Path
prefix = 'boot.configs.mrr-w29.extra.cmdline = '
lines = [line for line in Path(sys.argv[2]).read_text().splitlines() if line.startswith(prefix)]
if len(lines) != 1:
    raise SystemExit('error: expected exactly one explicit Linux command line')
cmdline = json.loads(lines[0][len(prefix):])
if not isinstance(cmdline, str) or not cmdline.isascii() or len(cmdline) >= 512:
    raise SystemExit('error: SimpleInit EFI command line must fit CHAR16[512] including NUL')
with open(sys.argv[1], 'rb') as stream:
    header = stream.read(64)
    if len(header) != 64 or header[:2] != b'MZ':
        raise SystemExit('error: SimpleInit UEFI boot requires an EFI-stub kernel (missing MZ)')
    pe_offset = struct.unpack_from('<I', header, 60)[0]
    if not 64 <= pe_offset < 4096:
        raise SystemExit('error: invalid kernel PE header offset')
    stream.seek(pe_offset)
    pe = stream.read(96)
    if len(pe) != 96 or pe[:4] != b'PE\0\0' or struct.unpack_from('<H', pe, 4)[0] != 0xaa64:
        raise SystemExit('error: not an AArch64 PE/COFF kernel')
    if struct.unpack_from('<H', pe, 24)[0] != 0x20b or struct.unpack_from('<H', pe, 92)[0] != 10:
        raise SystemExit('error: kernel must be a PE32+ EFI application')
if header[56:60] != b'ARM\x64':
    raise SystemExit('error: not an arm64 Linux Image')
print('arm64 Image header size:', struct.unpack_from('<Q', header, 16)[0])
PY
echo "offline payload checks passed: $ESP (hardware validation still required)"
