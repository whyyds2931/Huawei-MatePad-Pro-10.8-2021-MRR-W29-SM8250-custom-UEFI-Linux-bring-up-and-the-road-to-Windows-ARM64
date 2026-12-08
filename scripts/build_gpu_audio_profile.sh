#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
python3 "$ROOT/scripts/validate_gpu_audio_profile.py"

FEATURE_DTB_NAME=sm8250-huawei-mrr-w29-gpu-audio.dtb
DTB_NAME="$FEATURE_DTB_NAME" \
FEATURE_FRAGMENT=mrr-w29-gpu-audio.fragment \
SKIP_EXTRA_MODULES=1 \
  "$ROOT/scripts/build_kernel.sh"

PROFILE="$OUT/gpu-audio-profile"
mkdir -p "$PROFILE"
cp -f "$OUT/Image-mrr-w29" "$PROFILE/"
cp -f "$OUT/$FEATURE_DTB_NAME" "$PROFILE/"
cp -f "$OUT/kernel.config" "$PROFILE/"
FIRMWARE_ROOT="$OUT/firmware/qcom/sm8250/huawei/mrr-w29"
if [[ -f "$FIRMWARE_ROOT/adsp.mdt" && -f "$FIRMWARE_ROOT/cdsp.mdt" && \
      -f "$FIRMWARE_ROOT/slpi.mdt" && -f "$FIRMWARE_ROOT/venus.mdt" ]]; then
  printf '%s\n' \
    "MRR DSP/SLPI/Venus MDT bundles extracted from the stock modem image." \
    "Combined profile is not hardware validated. Use the separately tested v23 GPU diagnostic." \
    "SmartPA identity/calibration/playback remain unverified; do not flash this combined profile." \
    > "$PROFILE/STATUS.txt"
else
  printf '%s\n' "GPU/audio profile built offline; firmware and hardware validation are still required." \
    > "$PROFILE/STATUS.txt"
fi
echo "profile artifacts: $PROFILE"
