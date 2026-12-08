#!/usr/bin/env bash
# Separate microphone and speaker ASM sessions on the sleepfix1 baseline.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/arch-flash-dual-sync6-primary-audio1-sleepfix1"
NAME_TAG=dual-sync6-primary-audio1-sleepfix1-mic1
OUT="$ROOT/out/arch-flash-$NAME_TAG"
IMAGE="$ROOT/out/mrr-kona-mic1/Image-mrr-w29"
DTB="$BASE/dual-sync6-primary-audio1.dtb"
RAMDISK="$BASE/initramfs-dual-sync6-primary-audio1-sleepfix1.img"
test "$(sha256sum "$BASE/Image-mrr-w29" | cut -d' ' -f1)" = a683b7457ae752ac424bcac947384daed1bfd6a8bc4b97297cdc9d4498e47230
test "$(sha256sum "$DTB" | cut -d' ' -f1)" = d7da66c0232f4711db3ffb224f55bf919f6aebd77e8b01af1c59d1fdb767c29f
test "$(sha256sum "$RAMDISK" | cut -d' ' -f1)" = ca20749fa22f149a276fec8e2a109198cfcc426b0eb977f84033a306bd38e972
PKG_NAME="$NAME_TAG" OUT="$OUT" KERNEL="$IMAGE" DTB="$DTB" RAMDISK="$RAMDISK" \
 RECOVERY_BASE="$BASE/recovery-dual-sync6-primary-audio1-sleepfix1.img" \
 VBMETA_BASE="$BASE/recovery_vbmeta-dual-sync6-primary-audio1-sleepfix1-unlocked.img" \
 bash "$ROOT/scripts/package-arch-flash.sh"
cat > "$OUT/STATUS.txt" <<'EOF'
Microphone session1 candidate, hardware validation pending.
Baseline: dual-sync6-primary-audio1-sleepfix1.
Only mrr-kona machine driver object and kernel generated link metadata rebuilt.
MultiMedia1 stays playback-only; MultiMedia2 becomes capture-only, with its
static DAPM route connected to TX_CODEC_DMA_TX_3. Other FEs stay playback-only.
DT, ramdisk, RT8555 module, first 32 MiB boot stage and vbmeta unchanged.
Use fastboot reboot recovery, never ordinary reboot.
Rollback: recovery + recovery_vbmeta from baseline directory above.
EOF
cmp "$DTB" "$OUT/$(basename "$DTB")"
cmp "$RAMDISK" "$OUT/$(basename "$RAMDISK")"
(cd "$OUT" && sha256sum -c SHA256SUMS)
