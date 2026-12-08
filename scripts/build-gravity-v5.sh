#!/usr/bin/env bash
# gravity-v5: gravity-v4 plus the namespace-corrected persisted JSON registry.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v5" \
BUILD_TAG=gravity-v5 \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
SENSOR_PATH_COMPAT=1 \
  bash "$ROOT/scripts/build-gravity-v2.sh"
