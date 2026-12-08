#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
OUT_AUDIO="${AUDIO_BUILD_OUTPUT:-$ROOT/out/kernel-audio-v38}"
V38_CFG="$ROOT/out/candidate-v38-gpu-userdata-fallback/kernel.config"

[[ -s "$V38_CFG" ]] || { echo "missing v38 config: $V38_CFG" >&2; exit 1; }
mkdir -p "$OUT_AUDIO"
if [[ ! -s "$OUT_AUDIO/.config" ]]; then
  cp "$V38_CFG" "$OUT_AUDIO/.config"
  printf '\nCONFIG_SND_SOC_MRR_KONA=m\n' >> "$OUT_AUDIO/.config"
fi

cd "$KERNEL_SRC"
make O="$OUT_AUDIO" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
make O="$OUT_AUDIO" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)" modules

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
