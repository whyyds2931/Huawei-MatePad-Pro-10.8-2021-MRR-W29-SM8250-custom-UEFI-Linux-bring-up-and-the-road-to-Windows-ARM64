#!/usr/bin/env bash
# Build-only v83 recovery FIT package: delayed WCD938x route after registration.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v82.sh"
tmp="$(mktemp "$ROOT/scripts/.v83-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v82/dualboot-mrr-w29-v83/g' \
  -e 's/V82-STATUS/V83-STATUS/g' \
  -e 's/v82/v83/g' \
  "$src" > "$tmp"
bash "$tmp"
