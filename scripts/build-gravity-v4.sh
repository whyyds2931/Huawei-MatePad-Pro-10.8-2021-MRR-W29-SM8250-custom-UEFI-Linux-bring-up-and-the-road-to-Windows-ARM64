#!/usr/bin/env bash
# gravity-v4: gravity-v3 with the exact W29 registry/config compatibility paths.
# Image and DTB are inherited byte-for-byte from gravity-v1/v102 audio.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="$ROOT/out/gravity-v1" \
OUT_GRAVITY="$ROOT/out/gravity-v4" \
BUILD_TAG=gravity-v4 \
SENSOR_VENDOR_CONFIG="$ROOT/tmp/stock-vendor-config" \
SENSOR_ODM_CONFIG="$ROOT/tmp/stock-odm-config" \
HW_PLATFORM=MTP \
SENSOR_PATH_COMPAT=1 \
  bash "$ROOT/scripts/build-gravity-v2.sh"
