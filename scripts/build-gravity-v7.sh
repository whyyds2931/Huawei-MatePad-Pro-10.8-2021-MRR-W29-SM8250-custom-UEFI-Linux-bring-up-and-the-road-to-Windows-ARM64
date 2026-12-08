#!/usr/bin/env bash
# gravity-v7: v6 registry namespace with the stock registry protocol version.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v7" \
BUILD_TAG=gravity-v7 \
RPC_BUILD="$ROOT/tmp/hexagonrpc-build-v6" \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
SENSOR_PATH_COMPAT=1 \
REGISTRY_VERSION=20 \
  bash "$ROOT/scripts/build-gravity-v2.sh"
