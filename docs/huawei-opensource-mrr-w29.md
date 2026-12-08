# MRR-W29 hardware facts from Huawei's source release

The archive `MRR-W29-W39_HarmonyOS4.0.0_opensource.tar.gz` contains the
vendor device-tree overlay for the exact `MRR/W29_VA` board.  The relevant
files are under `kernel/arch/arm64/boot/dts/vendor/qcom/kona/MRR/`.

The overlay identifies the board as:

- board id `8304 0` (`0x2070`), product `MRR-W29`, hardware `SH1MARXDLM`;
- Qualcomm Kona/SM8250, with the MRR common USB and PCIe descriptions;
- an AUO OTM1901A 10.8-inch video-mode panel (`dsi_marx_auo_otm1901a_10p8_1080p_video_default`);
- Goodix GTX8 touch on the QUPv3 I2C controller, reset GPIO 38 and IRQ GPIO 39,
  with a 1600 by 2560 coordinate range;
- panel reset GPIO 75 and the panel bias/backlight control on the Huawei
  QUP11 I2C path;
- Huawei's charging and fuel-gauge configuration from the MRR common overlay.

The released tree is a Huawei 4.19 vendor kernel.  Its `huawei,lcd_panel` and
`huawei,ts_kit` bindings cannot be copied directly into a mainline kernel.
The mainline bring-up keeps the panel and incompatible generic touch nodes
disabled and uses the UEFI-provided simple framebuffer. Live v11/v12 tests
identified GT7382 at I2C13/0x5d and verified finger input through the separate
diagnostic module in `drivers/mrr-gt7382/`. Native DRM panel/backlight control
remains unimplemented. Avoiding the previously guessed Novatek SPI devices
does not prove the cause of an earlier reset.
The package includes multiple board revisions; VA selection still requires
live-board evidence. The connected tablet currently runs HarmonyOS 4.2,
so this 4.0 source package is hardware reference, not a full matching firmware.

The battery thermistor uses PM8150B ADC5 channel 0x2a (30K pull-up), with
`qcom,lut-index = <1>` in the vendor PMIC description. The selected vendor
`adcmap_batt_therm_30k_6125` curve is used by the local kernel patch; IIO returns
milli-C, while power_supply exposes deci-C. v12 read 25.5–25.6°C on the tablet.
This validates the measurement path and unit conversion, not charger control
or absolute calibration against an external thermometer.

## GPU、DSP 音频与按键候选配置

参考 `CoWave-Fall/linux-on-arm-matepad11` 的 PMIC GPIO 上拉和按键初始状态处理后，
MRR-W29 的 v18 UEFI 按键驱动已通过 QEMU mock 检查，并在真机上验证音量键移动、
电源键确认。实现不写 PMIC 配置，启动时会忽略已按住的按键，避免电源键被误当成
菜单确认。

更正：Huawei MRR-W29 VA 开源 DTS 列出四个 NXP SmartPA 候选（0x34–0x37），
同时还有 0x30–0x33、0x50–0x53 等替代型号，不能由此确认本机是 TFA9895。
此前使用 `nxp,tfa9895` 的候选配置未经真机验证，不应直接启用功放。
最新 DSP 和无线验证见 [radio-audio-bringup.md](radio-audio-bringup.md)。

`out/gpu-audio-profile/` 已生成 Image、DTB 和配置，并通过设备树静态检查；读回包
目前没有 `adsp.mbn`、`slpi.mbn`、`a650_zap.mbn` 等专有固件，因此候选配置暂不
刷入真机，默认 v18/bring-up 路径保持不变。
