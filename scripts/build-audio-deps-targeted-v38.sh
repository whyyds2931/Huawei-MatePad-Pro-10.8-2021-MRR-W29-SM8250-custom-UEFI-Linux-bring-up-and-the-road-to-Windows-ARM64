#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
OUT_AUDIO="${AUDIO_BUILD_OUTPUT:-$ROOT/out/kernel-audio-v38}"
cd "$KERNEL_SRC"
for dir in sound/core sound/soc drivers/soundwire drivers/soc/qcom sound/soc/qcom sound/soc/qcom/qdsp6 net/qrtr; do
  echo "== building $dir =="
  KBUILD_MODPOST_WARN=1 make O="$OUT_AUDIO" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" M="$dir" modules
done

DEST="$ROOT/out/candidate-v49-kona-audio-package/stack-modules-v38"
rm -rf "$DEST"
mkdir -p "$DEST"
find "$OUT_AUDIO" -type f -name '*.ko' -print0 |
  while IFS= read -r -d '' module; do
    case "$(basename "$module")" in
      sound_core.ko|snd.ko|snd-timer.ko|snd-pcm.ko|snd-compress.ko|snd-pcm-dmaengine.ko|snd-hwdep.ko|snd-soc-core.ko|\
      soundwire-bus.ko|soundwire-qcom.ko|qrtr.ko|qrtr-smd.ko|qmi_helpers.ko|qcom_glink_smem.ko|qcom_pil_info.ko|qcom_common.ko|qcom_q6v5.ko|qcom_q6v5_adsp.ko|qcom_q6v5_pas.ko|qcom_sysmon.ko|\
      pdr_interface.ko|qcom_pdr_msg.ko|apr.ko|\
      snd-soc-qcom-common.ko|snd-soc-qcom-offload-utils.ko|snd-soc-qcom-sdw.ko|\
      q6core.ko|q6afe.ko|q6afe-dai.ko|q6afe-clocks.ko|q6adm.ko|q6routing.ko|\
      q6asm.ko|q6asm-dai.ko|q6apm.ko|q6apm-dai.ko|q6apm-lpass-dais.ko|snd-q6apm.ko|\
      q6prm.ko|q6prm-clocks.ko|snd-q6dsp-common.ko|snd-soc-mrr-kona.ko)
        cp -f "$module" "$DEST/"
        ;;
    esac
  done
for required in sound_core.ko snd.ko snd-timer.ko snd-pcm.ko snd-compress.ko snd-soc-core.ko \
  soundwire-bus.ko soundwire-qcom.ko pdr_interface.ko qcom_pdr_msg.ko apr.ko q6apm.ko snd-soc-mrr-kona.ko; do
  [[ -s "$DEST/$required" ]] || { echo "missing built module: $required" >&2; exit 1; }
done
(cd "$DEST" && sha256sum *.ko > SHA256SUMS)
echo "audio dependency modules ready: $DEST"
