# v57 audio design audit

This candidate is deliberately not a flash instruction.  It is the first
audio image that must pass the offline gate before any device write.

## What is reused

The DBY-W09 project is also SM8250 and has working WCD938x capture and Primary
TDM speakers.  Only its four mainline fixes are reused:

* pass TDM data-out, sync polarity and one-bit delay into the AFE packet;
* configure and enable the TDM group device before starting a port;
* map `S32_LE` to a 32-bit ADM COPP;
* use Primary TDM, four 32-bit slots and a 6.144 MHz clock.

The MRR-W29 vendor tree is kept for the board-specific pieces: WCD938x
SoundWire addresses, five analog microphone routes, reset GPIO32 and the
four AW88262 amplifiers at I2C 0x30..0x33.  The DBY TFA9874 nodes are not used.

## Why the first candidate is capture-only

The four MRR amplifiers need an AW88262 (PID 0x1852) driver and the extracted
Huawei calibration/configuration files.  The upstream AW88261/TFA drivers are
not drop-in compatible.  Probing that path before the codec capture chain is
known to work adds a second independent failure source.  v57 therefore removes
the speaker and WCD playback links and tests only WCD938x/SoundWire capture.

The ADSP, APR/QRTR, SoundWire transport, Q6AFE/Q6ADM/Q6ASM and ASoC core are
built in.  The machine driver is the only loadable audio object; its QCOM
common, SoundWire helper, and LPASS CPU/platform/DMA sources are folded into
that same `.ko`.  This removes the helper-module load ordering that caused the
v52-v56 `Unknown symbol` failures.  The module is loaded after the desktop
has started, so a codec probe failure can be logged and unloaded without
blocking the display, USB diagnostics or userdata fallback.

## Hard stop conditions before flashing

The candidate is rejected if any of these are true:

* the DT contains both the generic `qcom,sm8250-sndcard` and MRR machine
  compatible;
* the old `qcom,mrr-audio-compat` timeout patches are used;
* any required Q6/QRTR/SoundWire/ASoC transport dependency is a module;
* source markers for the four DBY fixes are missing;
* the build has unresolved symbols, AFE/SoundWire timeout suppression, or no
  composite machine-module artifact;
* no `/proc/asound/cards` and capture PCM appear in a later hardware log.

This keeps the known v38 desktop/userdata/GPU path as the recovery baseline;
no userdata, HarmonyOS partition, or backup restore is part of v57.

## Offline result (2026-11-13)

The candidate built successfully with zero compiler or `modpost` errors.  The
final configuration has Q6AFE/Q6ADM/Q6ASM, APR/QRTR, SoundWire/QCOM and
WCD938x built in; `CONFIG_SND_SOC_SM8250` is disabled.  The composite module
contains `mrr-kona`, `common`, `sdw`, `lpass-cpu`, `lpass-platform` and
`lpass-cdc-dma`, and its modpost symbol table has no unresolved helper symbols.

Artifacts are in `out/candidate-v57-audio-capture/` and the no-flash bundle is
in `out/package-v57-audio-capture/`.  SHA-256 values are recorded in each
directory's `SHA256SUMS`.  No boot, patch, userdata or HarmonyOS partition was
written while producing this candidate.
