#!/usr/bin/env bash
# Build-only v77 recovery FIT package: reset/flush SoundWire on failed resume.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v76.sh"
tmp="$(mktemp "$ROOT/scripts/.v77-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v76/dualboot-mrr-w29-v77/g' \
  -e 's/candidate-v77-static-route/candidate-v76-static-route/g' \
  -e 's/V76-STATUS/V77-STATUS/g' \
  -e 's/v76/v77/g' \
  -e 's/candidate-v77-static-route/candidate-v76-static-route/g' \
  "$src" > "$tmp"
bash "$tmp"
