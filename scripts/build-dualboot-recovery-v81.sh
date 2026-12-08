#!/usr/bin/env bash
# Build-only v81 recovery FIT package: enable WCD938x capture route at probe.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v80.sh"
tmp="$(mktemp "$ROOT/scripts/.v81-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v80/dualboot-mrr-w29-v81/g' \
  -e 's/V80-STATUS/V81-STATUS/g' \
  -e 's/v80/v81/g' \
  "$src" > "$tmp"
bash "$tmp"
