#!/usr/bin/env bash
# Build-only v84 recovery FIT package from the verified, newly compiled image.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v83.sh"
tmp="$(mktemp "$ROOT/scripts/.v84-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v83/dualboot-mrr-w29-v84/g' \
  -e 's/V83-STATUS/V84-STATUS/g' \
  -e 's/v83/v84/g' \
  "$src" > "$tmp"
bash "$tmp"
