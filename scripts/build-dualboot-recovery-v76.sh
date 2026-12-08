#!/usr/bin/env bash
# Build-only v76 recovery FIT package. This script never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v75.sh"
tmp="$(mktemp "$ROOT/scripts/.v76-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/candidate-v75-swrm-recovery/candidate-v76-static-route/g' \
  -e 's/dualboot-mrr-w29-v75/dualboot-mrr-w29-v76/g' \
  -e 's/V75-STATUS/V76-STATUS/g' \
  -e 's/v75/v76/g' \
  "$src" > "$tmp"
bash "$tmp"
