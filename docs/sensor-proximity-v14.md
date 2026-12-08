# MRR-W29 proximity v14 experiment

## Scope

v14 is a repack of the verified v13 QRD sensor image. It changes one logical
setting only: `kona_sns_motion.json` sets `unsupported_proximity` from `1` to
`0`. The three copies in the initramfs (`vendor`, `odm`, and the Huawei sensor
registry path under `/usr/share/qcom/...`) are kept identical.

Image, DTB, `hw_platform=QRD`, TCS3408 ALS, BMI160 gravity, audio, microphone,
speaker, SmartPA/TDM, and vibrator content are unchanged. v13 remains the
known-good rollback and v14 has not been flashed.

## Evidence and limitation

The v13 runtime reported no proximity instance. The QRD registry contains
`sx932x_0` and `aw9610x_0`, which are SAR configurations, while the W29 DTS
does not expose an AP-side optical proximity I2C node. `kona_sns_motion.json`
also explicitly declared `unsupported_proximity=1`. Clearing that flag is a
bounded experiment; it does not prove that a physical proximity device exists.

Success requires a real `proximity` SUID and samples in
`/run/mrr-ssc-gravity/proximity`. If the SUID remains absent, the remaining
blocker is sensor hardware/SEE registry selection, not the Linux client.

## Artifact

`out/gravity-v14-proximity-enable/` contains the recovery image, unlocked
vbmeta, unchanged Image/DTB, modified initramfs, hashes, and status.

## Runtime result

v14 was flashed and booted on 2026-11-19. Device-side inspection confirmed
`unsupported_proximity=0` in all three copies. The SEE client still logged
`SEE has no proximity instance; folio cover is GPIO110 SW_LID`; no proximity
SUID appeared and `/run/mrr-ssc-gravity/proximity` stayed empty. ALS continued
to provide a SUID and lux sample, gravity continued to stream, and the audio
card remained present. The full pulled log is
`logs/gravity-v14-proximity-runtime.log`.

This single-variable experiment therefore did not repair proximity. The
remaining blocker is the absence of a SEE sensor instance (likely hardware or
board-specific registry selection), not the explicit motion capability flag.
