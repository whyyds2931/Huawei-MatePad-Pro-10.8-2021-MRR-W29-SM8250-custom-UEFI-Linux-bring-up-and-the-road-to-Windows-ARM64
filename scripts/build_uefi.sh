#!/usr/bin/env bash
# Rebuild a matching v2 UEFI payload; never access or flash a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
EDK2_SRC="${EDK2_SRC:-$HOME/edk2-msm}"
STOCK="${1:?usage: build_uefi.sh /path/to/current-full-boot.img}"
PLATFORM="$EDK2_SRC/Platform/Huawei/sm8250"
SIMPLE="$EDK2_SRC/GPLDrivers/Library/SimpleInit"
MEMMAP="$PLATFORM/Library/mrr-w29/PlatformMemoryMapLib"
TAR_BIN="${TAR_BIN:-/usr/bin/tar}"
[[ -f "$PLATFORM/mrr-w29.dsc" && -f "$SIMPLE/scripts/gen-rootfs-source.sh" ]] || {
  echo "error: prepared MRR-W29 EDK2 tree missing at $EDK2_SRC" >&2; exit 1;
}
mkdir -p "$OUT/uefi-input-backups"
for file in AutoReturnDxe.c mrr-w29.dsc mrr-w29.fdf.inc MrrButtonsDxe.c MrrButtonsSpmi.h MrrButtonsDxe.inf MrrHarmonyApp.c MrrHarmonyApp.inf; do
  if [[ -e "$PLATFORM/$file" && ! -e "$OUT/uefi-input-backups/$file" ]]; then
    cp "$PLATFORM/$file" "$OUT/uefi-input-backups/$file"
  fi
  cp "$ROOT/edk2-src/$file" "$PLATFORM/$file"
done
mkdir -p "$MEMMAP"
for file in PlatformMemoryMapLib.c PlatformMemoryMapLib.inf; do
  if [[ -e "$MEMMAP/$file" && ! -e "$OUT/uefi-input-backups/$file" ]]; then
    cp "$MEMMAP/$file" "$OUT/uefi-input-backups/$file"
  fi
  cp "$ROOT/edk2-src/$file" "$MEMMAP/$file"
done

# These are MRR-W29 facts, not generic SM8250 defaults.  Refuse a build if a
# copied platform description silently points at another board geometry/map.
grep -q 'PcdMipiFrameBufferWidth|1600' "$PLATFORM/mrr-w29.dsc" || {
  echo 'error: MRR-W29 framebuffer width is not 1600' >&2; exit 1;
}
grep -q 'PcdMipiFrameBufferHeight|2560' "$PLATFORM/mrr-w29.dsc" || {
  echo 'error: MRR-W29 framebuffer height is not 2560' >&2; exit 1;
}
grep -q '0x9FFF0000, 0x10000' "$MEMMAP/PlatformMemoryMapLib.c" || {
  echo 'error: MRR-W29 64 KiB Runtime memory map is missing' >&2; exit 1;
}
python3 "$ROOT/scripts/wire-uefi-buttons.py" "$PLATFORM"

# Refuse to build against a stale external platform description.  A no-return
# image must remove AutoReturnDxe from the DSC, Apriori and device FV; keeping
# a no-op copy changes DXE allocations and is the v19/v20 failure mode.
grep -q 'Platform/Huawei/sm8250/MrrButtonsDxe.inf' "$PLATFORM/mrr-w29.dsc" || {
  echo 'error: MrrButtonsDxe is missing from the active DSC' >&2; exit 1;
}
grep -q 'Platform/Huawei/sm8250/MrrHarmonyApp.inf' "$PLATFORM/mrr-w29.dsc" || {
  echo 'error: explicit HarmonyOS menu application is missing from the active DSC' >&2; exit 1;
}
if grep -nE '^[[:space:]]*(INF|FILE DRIVER|Platform/).*AutoReturnDxe' \
    "$PLATFORM/mrr-w29.dsc" "$PLATFORM/Apriori.fdf.inc" "$PLATFORM/mrr-w29.fdf.inc"; then
  echo 'error: stale AutoReturnDxe reference remains in the active UEFI inputs' >&2
  exit 1
fi

# EDK2 reuses per-module outputs.  Remove only this platform's generated build
# tree so a previous AutoReturn/no-op build cannot leak into the new image.
if [[ "${UEFI_CLEAN_BUILD:-1}" == 1 ]]; then
  rm -rf "$EDK2_SRC/workspace/Build/mrr-w29"
fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Keep fonts and the local GUI; the optional browser remote GUI assets are
# unnecessary here. Compile the regenerated binary object as well as rootfs.c.
"$TAR_BIN" -C "$SIMPLE/root" --exclude=./usr/share/simple-init/gui-http -cf - . | "$TAR_BIN" -C "$work" -xf -
NOBUILD=1 bash "$SIMPLE/scripts/gen-rootfs-source.sh" "$SIMPLE" "$SIMPLE/build" "$work"
(cd "$SIMPLE/build" && "${CROSS_COMPILE}ld" -r -b binary -o rootfs_data.o rootfs.bin)
(cd "$EDK2_SRC" && ./build.sh -d mrr-w29 -t GCC5 --skip-rootfs-gen) >"$OUT/build-uefi.log" 2>&1
if grep -q 'AutoReturnDxe.inf' "$OUT/build-uefi.log"; then
  echo 'error: AutoReturnDxe was still compiled; refusing stale no-return output' >&2
  exit 1
fi
FV_LIST="$EDK2_SRC/workspace/Build/mrr-w29/RELEASE_GCC5/FV/FVMAIN.Fv.txt"
grep -qi '2F4B7C19-8D3A-4E6B-B152-90CA6D3E7704' "$FV_LIST" || {
  echo 'error: source keypad is absent from firmware volume' >&2; exit 1;
}
grep -qi '6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1' "$FV_LIST" || {
  echo 'error: HarmonyOS menu application is absent from firmware volume' >&2; exit 1;
}
if grep -qi '5BD181DB-0487-4F1A-AE73-820E165611B3' "$FV_LIST"; then
  echo 'error: generic keypad remains in firmware volume' >&2; exit 1;
fi
if grep -qi 'DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906' "$FV_LIST"; then
  echo 'error: AutoReturnDxe remains in firmware volume' >&2; exit 1;
fi
cp "$FV_LIST" "$OUT/FVMAIN.Fv.txt"
python3 "$ROOT/scripts/pack_uefi.py" "$STOCK" "$EDK2_SRC/tools/BootShim/BootShim.bin" \
  "$EDK2_SRC/workspace/Build/mrr-w29/RELEASE_GCC5/FV/SM8250_UEFI.fd" \
  "$EDK2_SRC/tools/mkbootimg.py" "$OUT/boot-uefi-v2.img"
