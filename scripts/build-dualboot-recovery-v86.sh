#!/usr/bin/env bash
# Build-only v86 speaker candidate: SmartPA driver built in + speaker DTB.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
src="$ROOT/scripts/build-dualboot-recovery-v85.sh"
tmp="$(mktemp "$ROOT/scripts/.v86-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v85/dualboot-mrr-w29-v86/g' \
  -e 's/V85-STATUS/V86-STATUS/g' \
  -e 's/v85/v86/g' \
  "$src" > "$tmp"
bash "$tmp"
