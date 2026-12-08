#!/usr/bin/env bash
set -euo pipefail

# Build-only candidate: keep the verified mic4-smp2p13 kernel/initramfs and
# make the USB controller bind as a device before any desktop handoff.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/mic4-smp2p13"
OUT="$ROOT/out/port-priority"
WORK="${PORT_PRIORITY_WORK:-/tmp/mrr-port-priority}"
MKIMAGE="${MKIMAGE:-$ROOT/build/u-boot-2026.10/tools/mkimage}"
DTB="$WORK/mic4-port-priority.dtb"
FIT="$WORK/fit-port-priority.img"
mkdir -p "$OUT" "$WORK"
cp -f "$BASE/mic4-otg10.dtb" "$DTB"

# OTG/role-switch can leave the role unresolved, so g_serial never gets a UDC.
# Force the known-good USB2 device path; all desktop/audio drivers are unchanged.
fdtput -t s "$DTB" /soc@0/usb@a6f8800/usb@a600000 dr_mode peripheral
fdtput -t s "$DTB" /soc@0/usb@a6f8800/usb@a600000 maximum-speed high-speed
fdtput -d "$DTB" /soc@0/usb@a6f8800/usb@a600000 usb-role-switch 2>/dev/null || true
fdtput -t x "$DTB" /soc@0/usb@a6f8800/usb@a600000 phys c2
fdtput -t s "$DTB" /soc@0/usb@a6f8800/usb@a600000 phy-names usb2-phy

# Reuse the exact compressed kernel payload from the verified FIT.  Recompressing
# Image changes gzip headers/blocks and needlessly invalidates the known baseline.
python3 "$ROOT/scripts/inspect-fit.py" "$BASE/fit-mic4-smp2p13.img" --extract "$WORK/extracted" >/dev/null
cp -f "$WORK/extracted/kernel.gz" "$WORK/Image.gz"
cp -f "$BASE/initramfs-mic4-loopfix.img" "$WORK/initramfs.img"
cat > "$WORK/fit.its" <<EOF
/dts-v1/;
/ {
 description = "MRR-W29 mic4 port-priority USB2 peripheral";
 #address-cells = <1>;
 images {
  kernel { data = /incbin/("$WORK/Image.gz"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 { algo = "sha256"; }; };
  ramdisk { data = /incbin/("$WORK/initramfs.img"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 { algo = "sha256"; }; };
  fdt { data = /incbin/("$DTB"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 { algo = "sha256"; }; };
 };
 configurations { default = "conf-1"; conf-1 { kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 { algo = "sha256"; }; }; };
};
EOF
"$MKIMAGE" -f "$WORK/fit.its" "$FIT" >/dev/null
cp -f "$BASE/recovery-mic4-smp2p13.img" "$OUT/recovery-port-priority.img"
dd if="$FIT" of="$OUT/recovery-port-priority.img" bs=1M seek=32 conv=notrunc status=none
cp -f "$BASE/recovery_vbmeta-mic4-smp2p13-unlocked.img" "$OUT/recovery_vbmeta-port-priority-unlocked.img"
cp -f "$DTB" "$OUT/mic4-port-priority.dtb"
(cd "$OUT" && sha256sum recovery-port-priority.img recovery_vbmeta-port-priority-unlocked.img mic4-port-priority.dtb > SHA256SUMS)
cat > "$OUT/STATUS.txt" <<EOF
Build-only port-priority candidate. Kernel/initramfs/first 32 MiB are copied
from verified mic4-smp2p13. Only DWC3 is forced to USB2 peripheral mode;
OTG/role-switch is removed so ttyGS0 can bind before desktop handoff.
No super/userdata writes. Flash only after fastboot is confirmed.
EOF
echo "wrote $OUT"
