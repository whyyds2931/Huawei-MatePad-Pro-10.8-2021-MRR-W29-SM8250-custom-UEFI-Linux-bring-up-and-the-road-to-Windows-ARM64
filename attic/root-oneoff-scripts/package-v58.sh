#!/usr/bin/env bash
set -euo pipefail
cd /mnt/h/matepad-linux
cfg=/home/whyyds/mrr-audio-v57-build/.config
printf 'CONFIG CHECK\n'
grep -E '^(CONFIG_PINCTRL_LPASS_LPI|CONFIG_PINCTRL_SM8250_LPASS_LPI|CONFIG_INTERCONNECT_QCOM_SM8250|CONFIG_SND_SOC_MRR_KONA|CONFIG_SND_SOC_QDSP6_AFE|CONFIG_SOUNDWIRE)=' "$cfg"
sha256sum out/candidate-v57-audio-capture/Image-mrr-w29 out/candidate-v57-audio-capture/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb out/candidate-v57-audio-capture/snd-soc-mrr-kona.ko
BASE_PROFILE=/mnt/h/matepad-linux/out/candidate-v56-adsp-usb CANDIDATE_ARTIFACTS=/mnt/h/matepad-linux/out/candidate-v57-audio-capture FLASH_PACKAGE_OUT=/mnt/h/matepad-linux/out/candidate-v58-audio-capture-flash bash scripts/build-audio-capture-v57-flash-candidate.sh