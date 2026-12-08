#!/usr/bin/env bash
set -euo pipefail
cp -f /mnt/h/matepad-linux/dts/sm8250-huawei-mrr-w29-radios.dts /home/whyyds/mrr-audio-v57-kernel/arch/arm64/boot/dts/qcom/
grep -Fq 'dtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-radios.dtb' /home/whyyds/mrr-audio-v57-kernel/arch/arm64/boot/dts/qcom/Makefile || printf '\ndtb-$(CONFIG_ARCH_QCOM) += sm8250-huawei-mrr-w29-radios.dtb\n' >> /home/whyyds/mrr-audio-v57-kernel/arch/arm64/boot/dts/qcom/Makefile
make -C /home/whyyds/mrr-audio-v57-kernel O=/home/whyyds/matepad-linux-build ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- qcom/sm8250-huawei-mrr-w29-radios.dtb
cp -f /home/whyyds/matepad-linux-build/arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-radios.dtb /mnt/h/matepad-linux/out/sm8250-huawei-mrr-w29-radios.dtb
sha256sum /mnt/h/matepad-linux/out/sm8250-huawei-mrr-w29-radios.dtb