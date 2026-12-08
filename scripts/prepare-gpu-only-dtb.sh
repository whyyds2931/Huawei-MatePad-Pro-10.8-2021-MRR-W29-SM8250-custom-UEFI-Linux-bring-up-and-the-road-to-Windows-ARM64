#!/usr/bin/env bash
# Turn the validated conservative MRR-W29 DTB into the tested GPU-only profile.
# Audio, remote-DSP and panel nodes stay disabled; only Adreno/GMU/zap are on.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
base="${GPU_ONLY_BASE_DTB:-$root/out/sm8250-huawei-mrr-w29-bringup.dtb}"
out="${GPU_ONLY_DTB:-$root/out/candidate-v54-usb-stable/sm8250-huawei-mrr-w29-gpu-only.dtb}"
command -v fdtput >/dev/null || { echo 'fdtput is required (run this in WSL)' >&2; exit 1; }
test -s "$base" || { echo "missing base DTB: $base" >&2; exit 1; }
mkdir -p "$(dirname "$out")"
cp -f "$base" "$out"
# The saved bringup artifact predates the source-side CPU cleanup on some
# checkouts. Remove these two provider dependencies explicitly so the stable
# kernel keeps using firmware LUT/interconnect votes without deferred probes.
for cpu in 0 100 200 300 400 500 600 700; do
  fdtput -d "$out" "/cpus/cpu@$cpu" interconnects 2>/dev/null || true
  fdtput -d "$out" "/cpus/cpu@$cpu" operating-points-v2 2>/dev/null || true
done
fdtput -t s "$out" /soc@0/gpu@3d00000 status okay
fdtput -t s "$out" /soc@0/gmu@3d6a000 status okay
fdtput -t s "$out" /soc@0/gpu@3d00000/zap-shader status okay
fdtput -t s "$out" /soc@0/gpu@3d00000/zap-shader firmware-name \
  qcom/sm8250/huawei/mrr-w29/a650_zap.mdt
test "$(fdtget -t s "$out" /soc@0/gpu@3d00000 status)" = okay
test "$(fdtget -t s "$out" /soc@0/gmu@3d6a000 status)" = okay
test "$(fdtget -t s "$out" /soc@0/sound status 2>/dev/null || echo disabled)" != okay
echo "GPU-only DTB ready: $out"
