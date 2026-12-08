#!/usr/bin/env bash
# gravity-v8: v7 plus writable HexagonFS/apps_std registry support.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v8" \
BUILD_TAG=gravity-v8 \
RPC_BUILD="$ROOT/tmp/hexagonrpc-build-v8" \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
SENSOR_PATH_COMPAT=1 \
REGISTRY_VERSION=20 \
  bash "$ROOT/scripts/build-gravity-v2.sh"
