#!/usr/bin/env bash
# Assemble the v57 audio candidate without creating or flashing a patch image.
# Keep the known v38 desktop/userdata initramfs as the boot baseline.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out}"
CANDIDATE="${CANDIDATE_ARTIFACTS:-$ROOT/out/candidate-v57-audio-capture}"
OUT="${PACKAGE_OUT:-$ROOT/out/package-v57-audio-capture}"

for f in \
  "$BASE/Image-mrr-w29" \
  "$BASE/sm8250-huawei-mrr-w29-bringup.dtb" \
  "$BASE/initramfs.img" \
  "$CANDIDATE/Image-mrr-w29" \
  "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
  "$CANDIDATE/snd-soc-mrr-kona.ko"; do
  [[ -s "$f" ]] || { echo "error: missing artifact: $f" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT/baseline-v38" "$OUT/audio-v57"
cp -f "$BASE/Image-mrr-w29" "$BASE/sm8250-huawei-mrr-w29-bringup.dtb" \
  "$BASE/initramfs.img" "$OUT/baseline-v38/"
cp -f "$CANDIDATE/Image-mrr-w29" \
  "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb" \
  "$CANDIDATE/snd-soc-mrr-kona.ko" "$CANDIDATE/kernel.config" \
  "$ROOT/scripts/load-kona-audio.sh" "$OUT/audio-v57/"
chmod 0755 "$OUT/audio-v57/load-kona-audio.sh"

cat > "$OUT/STATUS.txt" <<'EOF'
MRR-W29 audio capture candidate v57 (offline package)

The baseline-v38 directory preserves the known stable Linux desktop, touch,
userdata fallback and reduced-GPU-trail path.  The audio-v57 directory holds
the new Image/DTB and one composite machine module.  The module contains the
MRR machine driver plus QCOM common, SoundWire helper and LPASS CPU/platform/
DMA sources, so it has no helper .ko ordering dependency.

No boot, patch, userdata or HarmonyOS image was written.  Hardware testing
must first boot the baseline, copy snd-soc-mrr-kona.ko into the running Linux
root filesystem, load it after Xfce is stable, and collect /proc/asound/cards,
dmesg, SoundWire slave state and APR/AFE errors.  Only after that log review
should a boot/patch package be assembled.
EOF

(cd "$OUT" && sha256sum baseline-v38/* audio-v57/* > SHA256SUMS)
echo "offline v57 package ready: $OUT"
