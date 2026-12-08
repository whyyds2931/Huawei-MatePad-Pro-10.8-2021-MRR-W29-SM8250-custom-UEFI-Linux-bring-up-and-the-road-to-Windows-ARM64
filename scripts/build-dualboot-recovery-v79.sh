#!/usr/bin/env bash
# Build-only v79 recovery FIT package: force full SoundWire reset/re-enumeration.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v78.sh"
tmp="$(mktemp "$ROOT/scripts/.v79-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v78/dualboot-mrr-w29-v79/g' \
  -e 's/V78-STATUS/V79-STATUS/g' \
  -e 's/v78/v79/g' \
  "$src" > "$tmp"
bash "$tmp"
