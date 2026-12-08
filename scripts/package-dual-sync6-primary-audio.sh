#!/usr/bin/env bash
# DT-only repair: keep the exact working display kernel and ramdisk.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/arch-flash-arch-disp-v23-rt8555-dual-sync6"
PKG_NAME=dual-sync6-primary-audio1
OUT="$ROOT/out/arch-flash-$PKG_NAME"
WORK="$ROOT/.scratch/$PKG_NAME"
mkdir -p "$WORK"
DTB="$WORK/$PKG_NAME.dtb"
SOURCE_DTB="$BASE/arch-disp-v23-rt8555-dual-sync6.dtb"
IMAGE="$BASE/Image-mrr-w29"
RAMDISK="$BASE/initramfs-arch-disp-v23-rt8555-dual-sync6.img"
test "$(sha256sum "$IMAGE" | cut -d' ' -f1)" = a683b7457ae752ac424bcac947384daed1bfd6a8bc4b97297cdc9d4498e47230
test "$(sha256sum "$SOURCE_DTB" | cut -d' ' -f1)" = 0b923df2038495eb1fcf5d0c25de8e840abb869b8b8ade45457fdadf2d0193ec
test "$(fdtget -t x "$SOURCE_DTB" /sound/speaker-dai-link/cpu sound-dai)" = '104 38'
test "$(fdtget -t x "$SOURCE_DTB" /sound pinctrl-0)" = '137'
# Resolve the existing primary pin group by its contents, not by a label
# assumed from another DTB. Do not alter GPIO139's function or any pin values.
dtc -q -I dtb -O dts "$SOURCE_DTB" > "$WORK/before.dts"
python3 - "$WORK/before.dts" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
anchor = re.search(r'\bpri-mi2s-active-state\s*\{', s)
assert anchor, 'primary pin group missing'
start = anchor.end(); depth = 1; end = start
while depth:
    depth += (s[end] == '{') - (s[end] == '}'); end += 1
group = s[start:end]
assert 'phandle = <0x102>;' in group
for pin, function in [(138, 'mi2s0_sck'), (139, 'mi2s0_data0'), (140, 'mi2s0_ws')]:
    assert f'"gpio{pin}"' in group and f'"{function}"' in group
PY
cp "$SOURCE_DTB" "$DTB"
fdtput -t x "$DTB" /sound/speaker-dai-link/cpu sound-dai 104 18
fdtput -t x "$DTB" /sound pinctrl-0 102
dtc -q -I dtb -O dts "$DTB" > "$WORK/after.dts"
python3 - "$WORK/before.dts" "$WORK/after.dts" <<'PY'
import sys
before, after = (open(p).read() for p in sys.argv[1:])
assert before.count('pinctrl-0 = <0x137>;') == 1
assert before.count('sound-dai = <0x104 0x38>;') == 1
expected = before.replace('pinctrl-0 = <0x137>;', 'pinctrl-0 = <0x102>;').replace('sound-dai = <0x104 0x38>;', 'sound-dai = <0x104 0x18>;')
assert expected == after, 'unexpected DT change'
print('PASS: only speaker CPU DAI and sound pinctrl selection changed')
PY
diff -u "$WORK/before.dts" "$WORK/after.dts" > "$WORK/dtb.diff" || test "$?" = 1
PKG_NAME="$PKG_NAME" OUT="$OUT" KERNEL="$IMAGE" RAMDISK="$RAMDISK" DTB="$DTB" \
 RECOVERY_BASE="$BASE/recovery-arch-disp-v23-rt8555-dual-sync6.img" \
 VBMETA_BASE="$BASE/recovery_vbmeta-arch-disp-v23-rt8555-dual-sync6-unlocked.img" \
 bash "$ROOT/scripts/package-arch-flash.sh" > "$WORK/package.log"
cp "$WORK/dtb.diff" "$OUT/dtb.diff"
cat > "$OUT/STATUS.txt" <<EOF
$PKG_NAME: DT-only audio candidate; not verified on hardware at build time.
Base: $BASE
Kernel and initramfs are byte-identical to dual-sync6 (including paired RT8555).
Only two DT properties change:
  /sound/speaker-dai-link/cpu sound-dai: 0x104 0x38 -> 0x104 0x18
  /sound pinctrl-0: 0x137 (tertiary) -> 0x102 (primary)
Primary group contents, including GPIO139 MI2S0 function, remain unchanged.
References: v102 and arch-v9 through v9e Primary TDM route; later v9c/d/e
kernel fixes are already present in the current v23 kernel build tree.
No module loading, kernel rebuild or boot script change.
Boot command: fastboot -s UDT6R21714000933 reboot recovery
Rollback: dual-sync6 recovery and recovery_vbmeta in the base directory.
EOF
cmp "$IMAGE" "$OUT/Image-mrr-w29"
cmp "$RAMDISK" "$OUT/$(basename "$RAMDISK")"
(cd "$OUT" && sha256sum -c SHA256SUMS)
cat "$OUT/STATUS.txt"
