# MRR-W29 audio and microphone status

The v38 desktop remains the current baseline: GPU window trails are reduced,
with occasional residual ghosting.

The earlier audio candidates proved that the ADSP/APR framework can enumerate,
but the WCD938x capture chain was disabled after SoundWire interface-clock and
AFE vote timeouts. The speaker SmartPA path also requested a missing
`aw882xx_acf.bin` calibration file and was therefore unsuitable as a
microphone test.

v39 is a microphone-only candidate. It keeps the v38 GPU, userdata fallback,
touch and desktop startup, stages the MRR-W29 `adsp.mdt`/`adsp.b00`–`b18`
bundle, enables WCD938x, both SoundWire links and the RX/TX macros, and removes
the SmartPA playback link. Offline DTB, initramfs, ESP and patch validation
passed. Hardware validation is still required; do not claim microphone input
works until an actual recording test succeeds.
## v41 rollback note (2026-11-12)

The v41 AFE clock-vote compatibility candidate was flashed to the tablet,
but the device stopped in the early Linux console before the Xfce startup.
The diagnostic still showed no `/proc/asound` card. The tablet was returned to
the validated v38 GPU/userdata-fallback pair; Xorg and the Xfce session were
confirmed running afterward. No userdata or HarmonyOS partition was touched.

The Huawei MRR open-source `huawei-audio.dtsi` confirms five analog microphone
routes and a separate VA/DMIC graph, but it uses Huawei's vendor audio card and
firmware stack. The next audio candidate must isolate the WCD938x analog
capture graph from the VA macro and vendor-only routes before testing again.

## v43 rollback note (2026-11-12)

v43 staged `adsp`, `slpi`, and `cdsp` split firmware and enabled the WCD938x
capture graph. On hardware it stopped in the early Linux console with a
remoteproc firmware handshake failure; the ALSA card was not created. v43 was
rolled back to v38 by writing only `patch` and `boot`. `userdata` and the
HarmonyOS partitions were not touched. The next candidate must keep the v38
desktop path and bring up one remote processor at a time, starting with ADSP;
SLPI/CDSP must not be enabled together until each firmware handshake is
confirmed independently.

## v44 probe (built, not yet flashed)

The v44 DTB disables the WCD938x/SoundWire machine and disables SLPI/CDSP,
leaving only the ADSP remoteproc enabled. Its purpose is to determine whether
ADSP can hand over cleanly before reintroducing the codec graph. The v44 patch
and boot images are in `out/candidate-v44-audio-probe`; flashing still writes
only `patch` and `boot`.
