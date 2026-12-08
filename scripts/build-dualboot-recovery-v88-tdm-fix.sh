#!/usr/bin/env bash
# Build-only v88 TDM-fix recovery FIT. This script never flashes a device.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v88-tdm-fix"
for f in "$CANDIDATE/Image-mrr-w29.gz" \
         "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
         "$ROOT/out/candidate-v87-acf/initramfs.img"; do
  test -s "$f" || { echo "missing: $f (run the incremental TDM build first)" >&2; exit 1; }
done

src="$ROOT/scripts/build-dualboot-recovery-v74f.sh"
tmp="$(mktemp "$ROOT/scripts/.v88-tdm-fix-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/candidate-v74f-hclk-settle/candidate-v88-tdm-fix/g' \
  -e 's/dualboot-mrr-w29-v74f/dualboot-mrr-w29-v88-tdm-fix/g' \
  -e 's/V74F-STATUS/V88-TDM-FIX-STATUS/g' \
  -e 's/v74f/v88-tdm-fix/g' \
  -e 's/hclk settle 1ms/TDM AFE control and group-device fix/g' \
  "$src" > "$tmp"
STABLE_INITRAMFS_ROOT="$ROOT/out/candidate-v87-acf" bash "$tmp"

cat > "$ROOT/out/dualboot-mrr-w29-v88-tdm-fix/V88-TDM-FIX-STATUS.txt" <<'EOF'
Recovery FIT v88 TDM fix (build only; NOT flashed).

Changes relative to the booted v87 ACF image:
  * q6afe carries qcom TDM data-out/invert-sync/data-delay into the DSP;
  * q6afe configures/enables the TDM group device before port start;
  * the TERTIARY_TDM_RX_0 DT node has the four-slot Huawei framing values.

The initramfs and ACF are unchanged from the audited v87 speaker candidate.
EOF
echo "built recovery FIT v88-tdm-fix: $ROOT/out/dualboot-mrr-w29-v88-tdm-fix"
