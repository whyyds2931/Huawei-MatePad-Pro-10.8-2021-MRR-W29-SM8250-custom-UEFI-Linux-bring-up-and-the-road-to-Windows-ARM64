#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/env.sh"
QCOM="$KERNEL_SRC/arch/arm64/boot/dts/qcom"

[[ -d "$QCOM" ]] || { echo "error: qcom DTS directory missing: $QCOM" >&2; exit 1; }
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-common.dtsi" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-bringup.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-mic.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-probe.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-adsp-mic.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-kona.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-full.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge-safe.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v3.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v4.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v5.dts" "$QCOM/"
cp -f "$ROOT/dts/sm8250-huawei-mrr-w29-camss-v1.dts" "$QCOM/"

for name in sm8250-huawei-mrr-w29.dtb sm8250-huawei-mrr-w29-bringup.dtb \
            sm8250-huawei-mrr-w29-gpu-audio.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-mic.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-probe.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-adsp-mic.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-kona.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-full.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dtb \
            sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dtb; do
  grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += $name" "$QCOM/Makefile" || \
    printf '\ndtb-$(CONFIG_ARCH_QCOM) += %s\n' "$name" >> "$QCOM/Makefile"
done
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge-safe.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb-charge-safe.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v3.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v3.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v4.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v4.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v5.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios-usb3-peripheral-v5.dtb\n' >> "$QCOM/Makefile"
grep -Fq "dtb-\$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-camss-v1.dtb" "$QCOM/Makefile" || \
  printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-camss-v1.dtb\n' >> "$QCOM/Makefile"
echo "==> DTS installed in $QCOM"
