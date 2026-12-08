# MRR-W29 vibration v10

## Preserved baseline

`out/gravity-v9` remains the current bootable sensor/audio baseline. Its
Image, audio DTB, initramfs and sensor registry are not overwritten. The v9
configuration and validation record is retained in `out/gravity-v9/STATUS.txt`
and the `logs/gravity-v9-*` evidence files.

## Stock evidence

The W29 HarmonyOS source archive contains:

- `arch/arm64/boot/dts/vendor/qcom/kona/MRR/W29_VA/huawei-vibrator.dtsi`
- `drivers/leds/leds-qpnp-vibrator-gpio.c`

The stock DT uses GPIO72 with `vibrator_default` (pull-down) and
`vibrator_active` (pull-up), then enables a root node with compatible
`qcom,qpnp-vibrator-gpio`. The stock driver selects those pinctrl states,
registers a LED class device named `vibrator`, and provides `duration` and
`activate` sysfs attributes. It does not use the legacy PM8xxx register
vibrator and does not require a regulator property.

## v10 change boundary

The v10 candidate ports that stock driver contract into the mainline tree:

- `linux/drivers/leds/leds-qpnp-vibrator-gpio.c`
- `linux/drivers/leds/Kconfig` and `linux/drivers/leds/Makefile`
- `dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-vibrator.dts`

No audio, microphone, SmartPA, q6routing, sensor registry, or gravity
parameters are changed. The candidate is built in `out/gravity-v10-vibrator`
and is not flashed automatically.

## Build evidence

The module compiled against the v9 kernel ABI and passed strict modpost after
linking the existing v9 `vmlinux.o`/symbol set; the final modpost output has
no unresolved-symbol warnings. Its vermagic is `7.2.0-v9 SMP preempt
mod_unload aarch64`, matching the v9 Image. The v10 Image SHA-256 is identical
to v9; only the DTB and initramfs differ. The initramfs contains the module and
loads it from `load-v90-audio` after the existing audio closure.

Static DTB decompilation confirms exactly one
`qcom,qpnp-vibrator-gpio` node, two GPIO72 pinctrl states, and `status =
"okay"`. No device partition has been modified and no device experiment has
been run.

The guarded flashing helper is
`scripts/flash-gravity-v10-vibrator.ps1`; it performs a dry run unless
`-ConfirmFlash` is explicitly supplied. Once booted, the first test is:

```text
/bin/load-v90-audio
ls -l /sys/class/leds/vibrator
echo 300 > /sys/class/leds/vibrator/duration
echo 1 > /sys/class/leds/vibrator/activate
sleep 1
echo 0 > /sys/class/leds/vibrator/activate
dmesg | grep -i -E 'qpnp|vibrator|pinctrl' | tail -50
```

The v9 recovery and vbmeta files remain the rollback pair.
