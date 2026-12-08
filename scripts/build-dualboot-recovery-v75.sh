#!/usr/bin/env bash
# Build-only v75 recovery FIT package. This script never flashes a device.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v74f.sh"
test -s "$src" || { echo "missing source builder: $src" >&2; exit 1; }
tmp="$(mktemp "$ROOT/scripts/.v75-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

# Reuse the audited recovery-header/FIT construction byte-for-byte, changing
# only the candidate kernel, package name, and human-readable v75 labels.
sed \
  -e 's/candidate-v74f-hclk-settle/candidate-v75-swrm-recovery/g' \
  -e 's/dualboot-mrr-w29-v74f/dualboot-mrr-w29-v75/g' \
  -e 's/V74F-STATUS/V75-STATUS/g' \
  -e 's/v74f/v75/g' \
  -e 's/hclk settle 1ms/SWRM resume recovery/g' \
  -e 's/1 ms hclk settle delay in swrm_runtime_resume/SWRM recovery after frame-generator timeout/g' \
  -e 's/run scripts\/build-candidate-v75-swrm-recovery.sh first/run the v75 kernel build first/g' \
  "$src" > "$tmp"
bash "$tmp"
