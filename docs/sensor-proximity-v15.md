# MRR-W29 proximity v15 RPR0521RS experiment

## Evidence

The running device reports `hw_platform=QRD`, `platform_subtype_id=0`, and
`platform_version=65536`. The stock RPR0521RS registry files are restricted to
`hw_platform=MTP` and `platform_subtype_id=1`, so they cannot be selected by
the current SEE registry matcher. The v14 QRD experiment cleared
`unsupported_proximity`, but still produced no proximity SUID.

## v15 change

Based on v14, v15 adapts only the stock `sxr2130_trinity_rpr0521rs_0.json`
selection metadata in the vendor, odm, and Huawei registry copies:

```text
hw_platform:         MTP -> QRD
platform_subtype_id: 1   -> 0
platform_version:    65536 (unchanged)
```

The RPR0521RS hardware contract is unchanged: bus instance 5, address 0x38,
IRQ 89, two rails, and the original ALS/proximity calibration and thresholds.
Image, DTB, QRD TCS3408 ALS, gravity, audio, microphone, speaker, SmartPA/TDM,
vibrator, and v14 `unsupported_proximity=0` are unchanged.

This is a registry-selection experiment, not proof that an RPR0521RS device is
physically populated. Before the experiment, v14 and v13 were retained as
rollback versions.

## Runtime result

v15 was flashed and booted on 2026-11-19. The device showed the adapted
`QRD/subtype-0/version-65536` metadata, but SEE still logged
`SEE has no proximity instance`; no proximity SUID appeared and the proximity
file remained empty. ALS (`amsTCS37`), gravity, and the audio card remained
healthy. The complete pulled log is
`logs/gravity-v15-rpr0521rs-runtime.log`.

This rules out a simple platform-match omission for this RPR0521RS candidate.
The remaining blocker is now strongly bounded to absent hardware, an
unsupported/disabled SEE driver, or a different physical sensor registry.
