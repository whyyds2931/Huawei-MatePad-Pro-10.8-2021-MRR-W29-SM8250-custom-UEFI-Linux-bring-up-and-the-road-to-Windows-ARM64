#!/usr/bin/env bash
# Stage the opt-in simpledrm atomic-damage workaround into a desktop root.
# This only edits a host-side rootfs directory; it never writes a tablet.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${GPU_DAMAGE_SHIM:-$ROOT/out/gpu-damage-shim/libmrr-simpledrm-atomic.so}"
DEST_ROOT="${MRR_DESKTOP_ROOT:-/home/whyyds/mrr-desktop-build/root}"
[[ -f "$SRC" ]] || { echo "missing shim: $SRC" >&2; exit 1; }
[[ -d "$DEST_ROOT" ]] || { echo "missing desktop root: $DEST_ROOT" >&2; exit 1; }
mkdir -p "$DEST_ROOT/usr/local/lib"
install -m 0644 "$SRC" "$DEST_ROOT/usr/local/lib/libmrr-simpledrm-atomic.so"
sha256sum "$DEST_ROOT/usr/local/lib/libmrr-simpledrm-atomic.so" \
  > "$DEST_ROOT/usr/local/lib/libmrr-simpledrm-atomic.sha256"
printf 'staged %s into %s\n' "$SRC" "$DEST_ROOT/usr/local/lib"
