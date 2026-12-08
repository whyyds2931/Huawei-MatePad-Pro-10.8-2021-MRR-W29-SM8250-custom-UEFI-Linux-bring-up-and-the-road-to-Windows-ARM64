# v89 TDM backend flash and verification

Date: 2026-11-17 (Asia/Shanghai)

## Final flashed package

- Package: `out/dualboot-mrr-w29-v89-tdm-backend/`
- Recovery SHA-256: `18a8eea730e11a8904a40db6fd5c5880f466309a9f57da82894c781ba1dbf204`
- Recovery-vbmeta SHA-256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- Device: `UDT6R21714000933`
- Fastboot result: recovery and recovery-vbmeta both returned `OKAY`; reboot returned `OKAY`.

The final package uses the v88 speaker DTB unchanged (`4e5b75817a75906542c04b561a9260f33a520fd9d0920bd2917e41219a5eacef`).
An intermediate package accidentally used a capture-only DTB with the four AW882xx nodes disabled; it was not retained on the device after the corrected reflash.

## v89 source change

`linux/sound/soc/qcom/mrr-kona.c` now:

- selects RX mask `0x0f` for `TERTIARY_TDM_RX_0` playback;
- constrains that backend to four channels and `S32_LE`;
- leaves the WCD capture and MI2S paths unchanged.

The v87 ACF ramdisk and v88 q6afe/TDM DT changes are unchanged.

## Runtime result

- Kernel booted as `7.2.0-g9814fb2a88ea-dirty #45`.
- ACF present with SHA-256 `42b334591bb35c22206e35441e8c13c8234fe3ed5cbbed972ee817be7adf363f`.
- All four SmartPA DAPM nodes and `Tertiary TDM0 Playback` are present.
- With `TERT_TDM_RX_0 Audio Mixer MultiMedia1 = 1`, S16 FE playback reaches `HW_REFINE` and `HW_PARAMS`, but `PREPARE` still fails:

```text
AFE enable for port 0x9020 failed -22
fail to start AFE port 38
ASoC error (-22): at snd_soc_dai_prepare() on TERTIARY_TDM_RX_0
```

The temporary S32 userspace probe is rejected at `HW_PARAMS`, confirming the FE still advertises S16; this does not prove the backend S32 conversion is accepted by the DSP. Speaker playback is therefore **not fixed yet**.

Logs: `logs/v89-rev2-boot-check.txt`, `logs/v89-rev2-speaker-test.txt`, `logs/v89-rev2-speaker-test-s32.txt`.
