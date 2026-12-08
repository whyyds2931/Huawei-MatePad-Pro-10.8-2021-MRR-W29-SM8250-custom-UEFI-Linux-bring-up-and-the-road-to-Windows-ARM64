#!/usr/bin/env bash
# Build-only v80 recovery FIT package: default WCD938x capture DAPM route.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v79.sh"
tmp="$(mktemp "$ROOT/scripts/.v80-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v79/dualboot-mrr-w29-v80/g' \
  -e 's/V79-STATUS/V80-STATUS/g' \
  -e 's/v79/v80/g' \
  "$src" > "$tmp"
bash "$tmp"
