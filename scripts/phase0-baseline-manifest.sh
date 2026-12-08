#!/usr/bin/env bash
# Phase 0: freeze the current baseline before any Arch work.
#
# Records what the device currently boots and what can be restored, so a
# failed Arch experiment always has a documented way back.  Read-only: this
# script never writes to the device and never modifies the artifacts.
#
#   scripts/phase0-baseline-manifest.sh [output-file]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${1:-$ROOT/out/arch-v1/phase0-baseline.sha256}"
mkdir -p "$(dirname "$OUT")"

# Artifacts the current, user-validated system is built from.
BASELINE=(
    "out/stable-v2-drivers/initramfs-stable-v2.img"
    "out/desktop-v3/desktop-16g.img.gz"
    "out/desktop-v3/desktop-image.sha256"
    "Image-mrr-w29"
    "sm8250-huawei-mrr-w29-gpu-audio.dtb"
    "kernel.config"
    "boot-uefi-v2.img"
    "mrr-w29-esp.img"
    "config/mrr-w29-stable-v2.fragment"
)

{
    echo "# MRR-W29 Phase 0 baseline manifest"
    echo "# generated: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    echo "# host: $(uname -sr)"
    if git -C "$ROOT" rev-parse HEAD >/dev/null 2>&1; then
        echo "# git HEAD: $(git -C "$ROOT" rev-parse HEAD)"
        echo "# git dirty: $(git -C "$ROOT" status --porcelain | wc -l) modified paths"
    fi
    echo "#"
    echo "# SHA-256                                                            size        path"
} > "$OUT"

missing=0
for rel in "${BASELINE[@]}"; do
    path="$ROOT/$rel"
    if [ -f "$path" ]; then
        printf '%s  %12s  %s\n' "$(sha256sum "$path" | cut -d' ' -f1)" "$(stat -c %s "$path")" "$rel" >> "$OUT"
    else
        printf '%s  %12s  %s\n' 'MISSING' '-' "$rel" >> "$OUT"
        missing=$((missing + 1))
    fi
done

# Reboot targets: which payload the device currently boots from.
{
    echo
    echo "# restore notes"
    echo "#   Alpine/Xfce fallback  : out/desktop-v3/desktop-16g.img.gz  (already installed in userdata)"
    echo "#   Linux payload         : out/stable-v2-drivers/initramfs-stable-v2.img + Image-mrr-w29 + dtb"
    echo "#   stock Android/HarmonyOS: out/boot-stock.img (SHA-256 verified against the factory dump)"
    echo "#   Arch image (new)      : /data/mrr-linux/arch-root.img   <- never replaces desktop.img"
    echo "#   boot gate             : /data/mrr-linux/arch-boot.cfg   <- delete or set disabled to fall back"
    echo "#   enable/disable        : mrr-arch-boot {status|enable|disable} in the diagnostic shell"
} >> "$OUT"

cat "$OUT"
if [ "$missing" -gt 0 ]; then
    echo "warning: $missing baseline artifact(s) missing; regenerate them before flashing" >&2
fi
echo "manifest: $OUT"
