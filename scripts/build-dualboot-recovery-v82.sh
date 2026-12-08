#!/usr/bin/env bash
# Build-only v82 recovery FIT package: apply WCD938x route after card registration.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v81.sh"
tmp="$(mktemp "$ROOT/scripts/.v82-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v81/dualboot-mrr-w29-v82/g' \
  -e 's/V81-STATUS/V82-STATUS/g' \
  -e 's/v81/v82/g' \
  "$src" > "$tmp"
bash "$tmp"
