# Audio v84 microphone baseline and speaker bring-up

Date: 2026-11-17 (Asia/Shanghai)

> **Correction (2026-11-25): microphone acoustic function was NOT verified.**
> The historic test below only demonstrated that PCM capture started and returned
> nonzero samples. Startup transients/noise can satisfy that test. It did not
> demonstrate recorded speech or an acoustic test tone, so the claims of a
> working microphone and a known-good microphone rollback point are withdrawn.
> Current built-in microphone repair remains in progress; see the new test logs.

## Final microphone result

The final flashed recovery package is `out/dualboot-mrr-w29-v84`.

- Recovery SHA-256: `43cfb34785a791fc6e5bac69594fe6e86ecb1613c04c4c4e3345db3685a78764`
- Recovery vbmeta SHA-256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- Kernel payload SHA-256 in the v84 FIT: `0ee04ac7d3a16ef74c41fc5ac533cb9266994a6a1b8d65b175c5f7b89ee84ba3`

The microphone fix has two functional parts:

1. SoundWire resume/reset sequencing prevents the capture link from stalling.
2. The MRR Kona machine driver applies the WCD938x ADC/TX capture route after
   card registration using delayed work, rather than `card->late_probe`.

The delayed route avoids the earlier `snd_soc_card_late_probe() -> -ENOENT`
failure. v84 boot log confirms `defaulted four-channel WCD938x capture route`,
and `/proc/asound/cards` contains the Huawei card with PCM capture devices.

Final raw PCM test (`/tmp/pcm-cap-status.bin cap 2 4`):

- `HW_PARAMS rc=0`
- `PREPARE rc=0`
- `START rc=0`
- `bytes read=688128`
- `nonzero bytes=472810`
- per-channel peaks: `21 6 34 356`

This establishes PCM transfer only; it does not establish working microphone input.

## Speaker work starting point

The speaker path has not yet been declared fixed. The next investigation starts
from the same v84 baseline and will first enumerate mixer controls and playback
PCM capabilities, then run a short controlled playback test. Any speaker
change will be packaged as a new version and will preserve the v84 recovery and
vbmeta hashes for rollback.

The v84 package is a historical PCM bring-up point, not an acoustically verified microphone baseline.

The original-source and speaker-history index is recorded in
`docs/audio-original-source-and-speaker-history.md`. It maps the Huawei
`Code_Opensource` tree, the W29_VA SmartPA DTS/driver, the extracted AW88262
XML configuration, and the v86 ACF-firmware blocker.

## Speaker initial diagnosis

The running v84 device tree contains `mm1-dai-link`, `mm2-dai-link`,
`mm3-dai-link`, and `wcd-capture-dai-link`, but no `speaker-dai-link` under
`/proc/device-tree/sound`. The capture profile intentionally deletes the
speaker link and disables the four SmartPA nodes. The running kernel also has
no AW882xx/SmartPA probe messages, while the WCD938x SoundWire components do
bind. Therefore playback cannot reach a physical amplifier yet; the first
speaker candidate must restore a valid SmartPA DAI link and its I2C nodes,
then add the corresponding `MultiMedia1 -> RX_CODEC_DMA_RX_0` mixer route.

## Speaker candidate status

The v86 candidate compiles the SmartPA driver into the kernel and adds a
`Tertiary TDM0 Playback` link with four `awinic,aw882xx_smartpa` nodes. Its
kernel payload hash is
`00e9c8a33a5c0529e3e776f28ba087a6dcc098b17a377d0849f3f5f43b33c012`.
It has not been flashed. Static inspection of the driver shows that probe
requests `aw882xx_acf.bin`; that calibration/configuration firmware is not yet
present in the workspace, so flashing v86 before locating it would not be a
valid speaker test. v84 is only a historical PCM bring-up point, not a verified
microphone baseline. See `microphone-mic4-verified-20261125.md` for the new
acoustically verified result.
