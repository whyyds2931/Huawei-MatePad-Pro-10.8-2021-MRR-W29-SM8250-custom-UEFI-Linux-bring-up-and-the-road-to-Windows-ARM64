# MRR-W29 ALS/proximity v13 audit and experiment

## Observed blocker

The running v12 `mrr-ssc-gravity` client successfully discovers `accel`,
`gravity`, and `gyro` SUIDs, but the SEE replies to `ambient_light` and
`proximity` contain only the datatype and no instance SUID. The client logs
`SEE has no proximity instance`; `/run/mrr-ssc-gravity/lux` and
`/run/mrr-ssc-gravity/proximity` remain empty.

## Source/config evidence

The extracted W29 sensor registry contains:

- `tcs3408_i2c_0.json`, `bu27006_0.json`, `vd6281_0.json` with
  `hw_platform=[QRD]` for ambient-light candidates;
- `sx932x_0.json` and `aw9610x_0.json` with `hw_platform=[QRD]` for SAR/
  proximity candidates;
- `bmi160_0.json` with `hw_platform=[MTP, QRD]`, explaining why gravity works
  while ALS/proximity do not under the current `MTP` token.

The current gravity-v2/v12 packaging writes `MTP` to the HFS
`socinfo/hw_platform` file. No AP-side ALS/proximity I2C node is present in
the W29 DTS; these sensors are owned by SLPI SEE through the registry.

## v13 experiment

`out/gravity-v13-sensors-qrd` is a repack of v12 changing only that HFS token
to `QRD`. Image, DTB, audio, microphone, SmartPA/TDM, vibrator and BMI160
gravity payloads are unchanged. v9/v12 remain the rollback/current baselines.
The package was flashed and booted on MRR-W29 (serial UDT6R21714000933) on
2026-11-19. Runtime verification showed `hw_platform=QRD`, an ambient-light
SUID (`amsTCS37`) and a non-empty `/run/mrr-ssc-gravity/lux` sample (`1.700`).
Gravity and the audio card remained available. No proximity SUID was exposed;
the client still reports `SEE has no proximity instance` and the proximity
sample file remains empty. v9/v12 rollback artifacts remain preserved.

This is an inference-driven experiment, not yet proof that QRD is the correct
board token. Success requires ambient-light/proximity SUIDs and non-empty
sample files after boot; otherwise the next blocker is the actual SLPI sensor
registry/hardware selection rather than an AP Linux driver.
