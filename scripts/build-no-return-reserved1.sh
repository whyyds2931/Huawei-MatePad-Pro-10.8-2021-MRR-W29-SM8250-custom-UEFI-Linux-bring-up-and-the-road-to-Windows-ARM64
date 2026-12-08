#!/usr/bin/env bash
# Build the MRR-W29 reserved1 config/log volume for the Linux-only UEFI.
# SimpleInit scans every eligible volume; keeping the same config in reserved1
# prevents an old HarmonyOS/continue config from overriding the patch ESP on
# the next reboot.  This image contains no BCB or Android boot data.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${NO_RETURN_OUT:-$ROOT/out/no-return-linux}"
IMAGE="${1:-$OUT/reserved1-no-return.img}"
CONF="$OUT/simpleinit.uefi.conf"

for tool in mkfs.fat mcopy; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 1; }
done
[[ -s "$CONF" ]] || { echo "missing no-return config: $CONF" >&2; exit 1; }

mkdir -p "$(dirname "$IMAGE")"
truncate -s 8160K "$IMAGE"
# reserved1 is only 8 MiB; the historical implementation used FAT16.
# Explicit two-sector clusters keep the 8 MiB image within FAT16's valid
# cluster-count range on dosfstools 4.x.
mkfs.fat -F 16 -s 2 -S 512 -n MRR_CFG "$IMAGE" >/dev/null
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat >"$tmp" <<'EOF'
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
locates.logfs.by_gpt_name = "reserved1"
locates.logfs.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@logfs:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
EOF
# Reuse only the boot selection/options. The ESP's logger target must not
# override the reserved1 log target when both config files are merged.
sed -e '/^locates\.esp\./d' -e '/^logger\./d' "$CONF" >>"$tmp"
mcopy -o -i "$IMAGE" "$tmp" ::/simpleinit.uefi.cfg
: >"$tmp"
mcopy -o -i "$IMAGE" "$tmp" ::/simpleinit.log
echo "reserved1 image ready: $IMAGE ($(stat -c %s "$IMAGE") bytes)"
