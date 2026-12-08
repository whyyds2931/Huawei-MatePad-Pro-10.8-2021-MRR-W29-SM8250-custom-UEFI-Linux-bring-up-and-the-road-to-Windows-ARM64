#!/usr/bin/env bash
# Layout v2: full 96 MiB boot backup, including the AVB footer.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
python3 "$ROOT/scripts/pack_patch.py" \
  "${1:-$OUT/mrr-w29-esp.img}" "${2:-$OUT/boot-stock.img}" \
  "${3:-$OUT/mrr-w29-patch-v2.img}"
