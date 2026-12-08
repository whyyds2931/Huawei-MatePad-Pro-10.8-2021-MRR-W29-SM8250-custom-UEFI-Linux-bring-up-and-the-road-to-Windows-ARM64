# Community driver reuse audit

Update 2026-11-11: the matching MRR zap has now been extracted and v23 GPU
initialization plus eight command/fence submissions passed on hardware. See
[the v23 validation report](gpu-v23-validation.md). The firmware-gated result
below records the earlier offline stage and is superseded for the GPU-only
diagnostic; the combined audio profile remains unvalidated.

The GPU request was checked against two SM8250 MatePad ports before changing
the MRR-W29 profile:

- [CoWave-Fall/linux-on-arm-matepad11](https://github.com/CoWave-Fall/linux-on-arm-matepad11)
  runs the Adreno 650 with mainline freedreno/GMU and a Huawei-signed zap
  shader.  Its `&gpu`, `&gmu`, `gpu_mem` reservation and firmware handling are
  the reusable parts for MRR-W29.
- [svesnav/linux-dby-w09](https://github.com/svesnav/linux-dby-w09) documents a
  working Adreno 650, primary TDM speakers, four NXP smart amplifiers, keys,
  battery and power management on the closely related DBY-W09 tablet.  Its
  board-specific GPIOs and firmware paths are not copied.

Correction after the v27 source audit: Huawei's MRR-W29 VA source lists
four NXP SmartPA **candidates** at I2C addresses `0x34` through `0x37`, all on
`qupv3_se3_i2c`, with reset GPIO 109 and IRQ GPIOs 126, 110, 112 and 158.
The feature DTB therefore maps all four devices to mainline `i2c3` and uses
`PRIMARY_TDM_RX_0`.  The previous split `i2c1`/`i2c3` AW88261 description was
only a placeholder and is disabled in the feature profile. The same source
also lists 0x30..0x33 and 0x50..0x53 alternatives. None establishes the
installed amplifier model; do not enable the historical TFA9895 profile
without runtime identification. See [radio/audio results](radio-audio-bringup.md).

The reusable GPU driver is source-complete, but the shader is a device-specific
blob.  The MRR modem FAT image does contain the matching `adsp`, `cdsp`, `slpi`
and `venus` MDT bundles.  `scripts/extract-modem-firmware.sh` extracts them
without modifying the image.  The readback still does not contain a verified
`a650_zap.mbn`, so the GPU path remains gated.  No DBY-W09 or Xiaomi firmware
is substituted.

## Current offline result

`out/gpu-audio-profile/` contains the built Image, DTB and merged config.
The merged configuration has `CONFIG_DRM_MSM=y` and
`CONFIG_SND_SOC_TFA989X=y`; the DTB contains the four MRR addresses and the
primary TDM settings.  It must remain separate from the v18 bring-up payload
until the matching GPU shader and SmartPA runtime firmware are extracted and
checked.  The stock modem extraction is staged under
`out/firmware/qcom/sm8250/huawei/mrr-w29/` and includes all four MDT bundles
and their segments; it is not copied into a flash image automatically.
