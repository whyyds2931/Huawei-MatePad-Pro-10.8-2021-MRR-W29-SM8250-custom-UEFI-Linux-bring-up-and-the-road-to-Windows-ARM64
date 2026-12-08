#!/usr/bin/env bash
# Build-only v89 recovery FIT: four-slot S32 tertiary TDM backend.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CANDIDATE="$ROOT/out/candidate-v89-tdm-backend"
for f in "$CANDIDATE/Image-mrr-w29.gz" \
         "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" \
         "$ROOT/out/candidate-v87-acf/initramfs.img"; do
  test -s "$f" || { echo "missing: $f" >&2; exit 1; }
done

src="$ROOT/scripts/build-dualboot-recovery-v74f.sh"
tmp="$(mktemp "$ROOT/scripts/.v89-tdm-backend-builder.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
sed \
  -e 's/candidate-v74f-hclk-settle/candidate-v89-tdm-backend/g' \
  -e 's/dualboot-mrr-w29-v74f/dualboot-mrr-w29-v89-tdm-backend/g' \
  -e 's/V74F-STATUS/V89-TDM-BACKEND-STATUS/g' \
  -e 's/v74f/v89-tdm-backend/g' \
  -e 's/hclk settle 1ms/four-slot S32 tertiary TDM backend/g' \
  "$src" > "$tmp"
STABLE_INITRAMFS_ROOT="$ROOT/out/candidate-v87-acf" bash "$tmp"

cat > "$ROOT/out/dualboot-mrr-w29-v89-tdm-backend/V89-TDM-BACKEND-STATUS.txt" <<'EOF'
Recovery FIT v89 TDM backend fix (build only; NOT flashed).

Changes relative to v88:
  * TERTIARY_TDM_RX_0 playback uses all four RX slots (mask 0x0f).
  * The tertiary speaker backend is constrained to 4 channels, S32_LE.
  * Other capture and MI2S backend constraints are unchanged.

The v87 ACF ramdisk and v88 q6afe/TDM speaker DTB are reused unchanged.
EOF
echo "built recovery FIT v89-tdm-backend: $ROOT/out/dualboot-mrr-w29-v89-tdm-backend"
