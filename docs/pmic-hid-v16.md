# MRR-W29 PMIC/HID v16 module ABI repair

## Runtime diagnosis

The running v15 kernel is `7.2.0-g9814fb2a88ea-dirty`. The initramfs carried
`mrr_gt7382.ko` and `rtc-pm8xxx.ko` built for
`7.2.0-g71f4068cb254-dirty`, so both were rejected with a vermagic mismatch.
The device therefore had no GT7382 diagnostic input device. PMIC core pieces
were present (SPMI arbiter, pwrkey, resin, and qcom-battery), but the RTC
module was also rejected.

## v16 change

v16 is an incremental repack of v15. It replaces only the two initramfs
modules with strict-modpost builds from the same `g9814` kernel build output:

- `mrr_gt7382.ko` — diagnostic I2C touch/HID input path;
- `rtc-pm8xxx.ko` — PMIC RTC path.

Image, DTB, sensor registry, ALS, gravity, audio, microphone, speaker,
SmartPA/TDM, vibrator, and all other modules are unchanged. The v16 initramfs
contains both modules with matching `g9814` vermagic and all package hashes
pass. v16 has not been flashed; v15 remains the current device version.

The GT7382 helper still registers the device on I2C bus 13 at address 0x5d;
this experiment first removes the ABI blocker. If no input device appears
after v16, the next issue is bus/controller readiness, not module vermagic.
