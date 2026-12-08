#!/usr/bin/env bash
# gravity-v3: gravity-v2 with the extracted W29 vendor/ODM sensor configs.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v3" \
BUILD_TAG=gravity-v3 \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
  bash "$ROOT/scripts/build-gravity-v2.sh"
