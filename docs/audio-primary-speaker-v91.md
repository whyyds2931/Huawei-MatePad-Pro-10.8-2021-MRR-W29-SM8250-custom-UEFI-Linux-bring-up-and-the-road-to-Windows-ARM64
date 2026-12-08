# MRR-W29 Primary TDM speaker attempt (v91)

This attempt keeps the validated microphone and v89 playback baseline and
changes only the speaker CPU DAI/AFE target from Tertiary TDM RX 0 to Primary
TDM RX 0.

## Static result

- Source: `dts/sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dts`
- Effective speaker link: `Primary TDM0 Playback`
- CPU DAI: `PRIMARY_TDM_RX_0` (Linux DAI 24 / `0x18`)
- Expected AFE port: `0x9000`
- Expected TDM group: `0x9100`
- WCD Capture remains DAI `0x78`.
- Codec list remains the four SmartPAs at I2C `0x30..0x33`.
- The flattened DTB contains one `speaker-dai-link`; no active Tertiary
  speaker link remains.
- The q6afe Primary and Tertiary nodes retain the same sync/data fields:
  sync mode 2, sync source 1, data out 0, inverted sync 0, data delay 1,
  data align 0.

The v89-to-v91 DT comparison is in
`out/v90-primary/retry-primary-from-v89/{v89-flat.dts,flattened-v91.dts}`:
the speaker link changes from DAI `0x38` to `0x18` and from the Tertiary route
name to the Primary route name; the WCD capture link is unchanged.

## FIT/package validation

`recovery-v91-primary-from-v89.img` is a 96 MiB recovery image with a FIT at
offset `0x02000000`. `dumpimage -l` validated three images:

- v89 kernel gzip, SHA-256
  `ec6c8fd47fa3176d084c84d43eab0c14533da42d508e89030282890d7bd79f39`
- v89 ACF/initramfs, SHA-256
  `147c122ba6c66dc274f359303f13b4e70e218175d47905ac03f3aa0c5ace1445`
- Primary v91 DTB, SHA-256
  `221173521c23797beca41b9651330d982f3cd25c72b7cce6b1faf8a1cf3b1096`

The recovery image and unlocked `recovery_vbmeta` are recorded in
`out/v90-primary/retry-primary-from-v89/SHA256SUMS`. The v89 package remains
untouched in `out/dualboot-mrr-w29-v89-tdm-backend/`.

## Device status

The package was flashed on 2026-11-18 08:57 CST. Fastboot returned `OKAY` for
both `recovery` and `recovery_vbmeta`; the tablet was left in fastboot and was
not rebooted. The v89 rollback package remains untouched.

The subsequent reboot command also returned `OKAY`. The tablet did not
reappear in `fastboot devices` or `adb devices`, but its USB serial shell on
`COM27` became available after a later retry.

The later serial retry reached the v91 diagnostic Linux shell. The Primary
mixer control was initially `0`, which explained the first userspace
`HW_PARAMS: Invalid argument`: there was no active DSP link. Setting only
`PRIMARY_TDM_RX_0 Audio Mixer MultiMedia1` to `1` made S16 FE HW_PARAMS pass,
then PREPARE reached the DSP and failed at the expected protocol point:

```text
qcom-q6afe ... cmd = 0x100ef returned error = 0x2
AFE enable for port 0x9000 failed -22
fail to start AFE port 18
ASoC error (-22): at snd_soc_dai_prepare() on PRIMARY_TDM_RX_0
```

The temporary mixer route was restored to `0` after the test. This isolates
the remaining failure to Primary TDM_CONFIG/DSP validation; it does not alter
the microphone route or any TDM payload. The raw test records are in
`logs/v91-primary-route-set-20261118.txt`,
`logs/v91-primary-prepare-s16-20261118.txt`,
`logs/v91-primary-dmesg-after-s16-20261118.txt`, and
`logs/v91-primary-route-restore-20261118.txt`.

When the tablet is in fastboot, use the guarded entry point:

```powershell
scripts\flash-v91-primary-from-v89.ps1
scripts\flash-v91-primary-from-v89.ps1 -ConfirmFlash
```

The first command is a dry run. `-ConfirmFlash` writes only `recovery` and
`recovery_vbmeta`; add `-Reboot` only when a reboot is intended.

After boot, use the existing PREPARE-only helper and probe from
`out/v90-primary/` to collect dmesg before/after logs. The expected signatures
are DAI 24, AFE `0x9000`, group `0x9100`, 48 kHz, four channels, S32_LE, four
32-bit slots, and RX mask `0x0f`.

## REA note

The requested reverse-engineering skill was applied to the shipped image
validation decision. REA's firmware-region provider is unavailable on this
Windows host because it requires a Linux Binwalk provider; the FIT and DTB
were therefore checked with the repository's U-Boot `dumpimage` and WSL `dtc`
tools instead. No runtime behavior is claimed until the device-side PREPARE
test is run.
