cd /home/whyyds/mrr-audio-v57-kernel
printf '%s\n' '--- pinctrl config dependencies ---'
rg -n 'PINCTRL_LPASS_LPI|SM8250_LPASS_LPI|INTERCONNECT_QCOM_SM8250' drivers/pinctrl/qcom drivers/interconnect/qcom drivers/interconnect/Kconfig* drivers/pinctrl/qcom/Kconfig
printf '%s\n' '--- SM8250 interconnect probe ---'
rg -n 'sm8250|probe|rpmh|icc_provider|register' drivers/interconnect/qcom/sm8250.c | head -100