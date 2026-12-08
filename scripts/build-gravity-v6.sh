#!/usr/bin/env bash
# gravity-v6: gravity-v5 with a rebuilt hexagonrpcd that serves the W29
# sensor registry through /odm and maps the writable persist parent.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v6" \
BUILD_TAG=gravity-v6 \
RPC_BUILD="$ROOT/tmp/hexagonrpc-build-v6" \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
SENSOR_PATH_COMPAT=1 \
  bash "$ROOT/scripts/build-gravity-v2.sh"
