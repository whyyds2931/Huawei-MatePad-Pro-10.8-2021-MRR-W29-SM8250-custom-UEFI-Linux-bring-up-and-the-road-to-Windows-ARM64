#!/usr/bin/env bash
# Assemble the v58 microphone candidate without creating or flashing a patch image.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASE="${BASE_PROFILE:-$ROOT/out}"
CANDIDATE="${CANDIDATE_ARTIFACTS:-$ROOT/out/candidate-v58-audio-capture}"
OUT="${PACKAGE_OUT:-$ROOT/out/package-v58-audio-capture}"

for f in \
  "$BASE/Image-mrr-w29" \
  "$BASE/sm8250-huawei-mrr-w29-bringup.dtb" \
  "$BASE/initramfs.img" \
  "$CANDIDATE/Image-mrr-w29" \
  "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dtb" \
  "$CANDIDATE/snd-soc-mrr-kona.ko"; do
  [[ -s "$f" ]] || { echo "error: missing artifact: $f" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT/baseline-v38" "$OUT/audio-v58"
cp -f "$BASE/Image-mrr-w29" "$BASE/sm8250-huawei-mrr-w29-bringup.dtb" \
  "$BASE/initramfs.img" "$OUT/baseline-v38/"
cp -f "$CANDIDATE/Image-mrr-w29" \
  "$CANDIDATE/sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dtb" \
  "$CANDIDATE/snd-soc-mrr-kona.ko" "$CANDIDATE/kernel.config" \
  "$ROOT/scripts/load-kona-audio.sh" "$ROOT/scripts/validate-audio-v58.py" \
  "$OUT/audio-v58/"
chmod 0755 "$OUT/audio-v58/load-kona-audio.sh"

cat > "$OUT/STATUS.txt" <<'EOF'
MRR-W29 audio capture candidate v58 (offline package)

baseline-v38 preserves the known stable Linux desktop, touch, userdata
fallback and reduced-GPU-trail path. audio-v58 contains the v57 kernel/module
plus the v58 DTB: LPASS LPI pinctrl no longer waits on q6afecc clocks and the
official MRR-W29 five-analog-microphone DAPM routes are restored.

No boot, patch, userdata or HarmonyOS image was written. Hardware testing must
first boot the baseline, copy snd-soc-mrr-kona.ko into the running Linux root
filesystem, load it after Xfce is stable, and collect /proc/asound/cards,
dmesg, SoundWire slave state and APR/AFE errors. Only after log review should
a boot/patch package be assembled.
EOF

(cd "$OUT" && sha256sum baseline-v38/* audio-v58/* > SHA256SUMS)
echo "offline v58 package ready: $OUT"
