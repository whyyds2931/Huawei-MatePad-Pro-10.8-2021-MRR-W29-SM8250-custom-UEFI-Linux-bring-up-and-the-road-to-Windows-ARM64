#!/usr/bin/env bash
# Assemble an offline, module-only Kona audio candidate from the v38 baseline.
# This intentionally does not create or flash a patch image.  The machine
# driver is kept outside initramfs so an audio probe failure cannot block Xfce.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"

BASE="${BASE_PROFILE:-$ROOT/out/candidate-v38-gpu-userdata-fallback}"
KONA="${KONA_ARTIFACTS:-$ROOT/out/kona-audio}"
required=(
  "$BASE/Image-mrr-w29"
  "$BASE/sm8250-huawei-mrr-w29-bringup.dtb"
  "$BASE/initramfs.img"
  "$KONA/Image-mrr-w29-kona"
  "$KONA/sm8250-huawei-mrr-w29-gpu-audio-kona.dtb"
  "$KONA/snd-soc-mrr-kona.ko"
)
for f in "${required[@]}"; do
  [[ -s "$f" ]] || { echo "error: missing artifact: $f" >&2; exit 1; }
done

OUT="${PACKAGE_OUT:-$ROOT/out/candidate-v49-kona-audio-package}"
rm -rf "$OUT"
mkdir -p "$OUT/offline-module" "$OUT/baseline"
cp -f "$KONA/Image-mrr-w29-kona" "$OUT/offline-module/Image-mrr-w29-kona"
cp -f "$KONA/sm8250-huawei-mrr-w29-gpu-audio-kona.dtb" "$OUT/offline-module/"
cp -f "$KONA/snd-soc-mrr-kona.ko" "$OUT/offline-module/"
cp -f "$KONA/kernel.config" "$OUT/offline-module/"
cp -f "$ROOT/scripts/load-kona-audio.sh" "$OUT/offline-module/"
chmod 0755 "$OUT/offline-module/load-kona-audio.sh"
cp -f "$BASE/Image-mrr-w29" "$BASE/sm8250-huawei-mrr-w29-bringup.dtb" \
      "$BASE/initramfs.img" "$OUT/baseline/"

cat > "$OUT/STATUS.txt" <<'EOF'
MRR-W29 Kona audio candidate v49 (offline only)

The candidate uses the v38 display/userdata-fallback baseline and a separate
Kona machine driver with Huawei's four-slot, 6.144 MHz TDM parameters.
The machine driver is deliberately not placed in initramfs and no patch image
was generated.  This prevents an audio probe failure from blocking the desktop.

Hardware testing requires the module to be copied into the running Linux root
filesystem and loaded manually after the desktop is stable.  Capture logs from
/proc/asound/cards, dmesg, SoundWire slaves and APR before considering a flash.
The offline-module directory includes load-kona-audio.sh for that controlled
probe; it does not run automatically.
HarmonyOS and userdata are untouched by this package.
EOF

(cd "$OUT" && sha256sum offline-module/* baseline/* > SHA256SUMS)
echo "offline package ready: $OUT"
