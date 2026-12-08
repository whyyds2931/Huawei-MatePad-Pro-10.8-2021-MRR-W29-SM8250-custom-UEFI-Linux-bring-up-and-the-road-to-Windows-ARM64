#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ $# -ge 2 ]] || { echo "usage: $0 DEST SOURCE [--bundles a650_zap ...]" >&2; exit 2; }
exec python3 "$ROOT/scripts/stage-qcom-firmware.py" "$@"
