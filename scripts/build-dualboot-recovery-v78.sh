#!/usr/bin/env bash
# Build-only v78 recovery FIT package: routing default + SoundWire FIFO guard.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v77.sh"
tmp="$(mktemp "$ROOT/scripts/.v78-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v77/dualboot-mrr-w29-v78/g' \
  -e 's/V77-STATUS/V78-STATUS/g' \
  -e 's/v77/v78/g' \
  "$src" > "$tmp"
bash "$tmp"
