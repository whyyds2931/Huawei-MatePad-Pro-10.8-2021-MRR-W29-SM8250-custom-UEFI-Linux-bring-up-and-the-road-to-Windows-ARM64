#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_AUDIO="${AUDIO_BUILD_OUTPUT:-$ROOT/out/kernel-audio-v38}"
MODULE_SOURCE="${AUDIO_MODULE_SOURCE:-$HOME/matepad-linux-kernel}"
DEST="$ROOT/out/candidate-v49-kona-audio-package/stack-modules-v38"
rm -rf "$DEST"
mkdir -p "$DEST"
find "$OUT_AUDIO" "$MODULE_SOURCE" -type f -name '*.ko' -print0 |
  while IFS= read -r -d '' module; do
    case "$(basename "$module")" in
      soundcore.ko|sound_core.ko|snd.ko|snd-timer.ko|snd-pcm.ko|snd-compress.ko|snd-pcm-dmaengine.ko|snd-hwdep.ko|snd-soc-core.ko|\
      soundwire-bus.ko|soundwire-qcom.ko|slimbus.ko|slim-qcom-ngd-ctrl.ko|qmi_helpers.ko|pdr_interface.ko|qcom_pdr_msg.ko|apr.ko|qcom_common.ko|\
      mc.ko|snd-rawmidi.ko|snd-soc-core.ko|soc-usb.ko|snd-usb-audio.ko|snd-usbmidi-lib.ko|snd-usb-audio-qmi.ko|snd-soc-qcom-common.ko|snd-soc-qcom-offload-utils.ko|snd-soc-qcom-sdw.ko|\
      q6core.ko|q6afe.ko|q6afe-dai.ko|q6afe-clocks.ko|q6adm.ko|q6routing.ko|\
      q6asm.ko|q6asm-dai.ko|q6apm-dai.ko|q6apm-lpass-dais.ko|snd-q6apm.ko|\
      q6prm.ko|q6prm-clocks.ko|q6usb.ko|snd-q6dsp-common.ko|snd-soc-mrr-kona.ko)
        cp -f "$module" "$DEST/" ;;
    esac
  done
if [[ -s "$DEST/soundcore.ko" && ! -s "$DEST/sound_core.ko" ]]; then
  cp -f "$DEST/soundcore.ko" "$DEST/sound_core.ko"
fi
for required in sound_core.ko snd.ko snd-timer.ko snd-pcm.ko snd-compress.ko snd-soc-core.ko \
  soundwire-bus.ko soundwire-qcom.ko pdr_interface.ko qcom_pdr_msg.ko apr.ko snd-soc-mrr-kona.ko; do
  [[ -s "$DEST/$required" ]] || { echo "missing built module: $required" >&2; exit 1; }
done
(cd "$DEST" && sha256sum *.ko > SHA256SUMS)
echo "collected: $DEST"
