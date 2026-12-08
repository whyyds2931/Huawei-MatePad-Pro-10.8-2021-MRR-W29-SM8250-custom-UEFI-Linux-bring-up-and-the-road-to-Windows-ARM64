#!/usr/bin/env bash
# Build-only v85 speaker candidate: v84 kernel + speaker-enabled DTB.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DTB_SRC="$ROOT/out/sm8250-huawei-mrr-w29-gpu-audio-capture-speaker-v84.dtb"
STAGE="$ROOT/out/candidate-v76-static-route"
test -s "$DTB_SRC"
cp -f "$DTB_SRC" "$STAGE/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb"
src="$ROOT/scripts/build-dualboot-recovery-v84.sh"
tmp="$(mktemp "$ROOT/scripts/.v85-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/dualboot-mrr-w29-v84/dualboot-mrr-w29-v85/g' \
  -e 's/V84-STATUS/V85-STATUS/g' \
  -e 's/v84/v85/g' \
  "$src" > "$tmp"
bash "$tmp"
