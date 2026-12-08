# MRR-W29 A650 v23 hardware validation — 2026-11-11

The v23 GPU diagnostic pair is flashable and has booted on UDT6R21714000933.
It is a diagnostic image, not an accelerated desktop or completed audio port.

## Sources and corrections

- `out/firmware-source/vendor2.img` matches the entire vendor extent in the
  supplied QCTool super image: SHA256
  `1a0b322ddba89659570971efff214cc0d0fc960a163417e7faa4c05b2ab25e56`.
  The older `vendor.img` was mis-extracted and begins with cust. Do not use it.
- GPU firmware was extracted by EROFS pathname using a locally compiled
  dump.erofs. `scripts/extract-gpu-firmware.py` reproduces extraction and writes
  the per-file size, hash and source manifest.
- Huawei zap MDT and b00/b01/b02 are checked against the complete stock ELF.
  This actual MRR bundle has a 1676-byte loadable segment, requiring 4096 bytes
  after page alignment. The earlier claim that it requires 16 KiB was not
  supported by the MRR binary. v23 preserves v18's reservation unchanged.
- Both v21 and v22 retain the v18 Image and external modules byte-for-byte.
  The original speculative GPU/audio source profile did not inherit the
  verified bring-up USB, framebuffer and CPU fixes; it now does, but remains
  separate and is not the flashed artifact.
- v21 bound Adreno as a component without a display master. v22 added the
  existing `msm.separate_gpu_kms=1` parameter and created `renderD128` while
  keeping simpledrm. The stock SQE v0.93 then failed the driver's minimum v0.95
  security version check.
- v23 uses generic A650 SQE v1.12 from
  https://gitlab.com/kernel-firmware/linux-firmware/-/raw/main/qcom/a650_sqe.fw
  (SHA256 `c863ceac3a823af215205d7803776bfdc68098c2c2a5d2fd05b4aa77cd336b4b`).
  LICENSE.qcom and NOTICE.qcom are included. Huawei-specific zap and original
  GMU remain unchanged. No firmware security/version checks were bypassed.

## Device results

- Fastboot returned OKAY for both patch and boot writes and reboot.
- The GPU/GMU initialized; log reports GMU v2.1.8 and `MSM GPU_ID=650`.
- Eight CP_NOP command buffers completed with fences 1 through 8, spaced by
  500 ms; `submit_exit=0`. This tests command execution and synchronization,
  not rendered pixels, GL/Vulkan correctness, or sustained performance.
- USB serial COM26, GT7382 input, power, volume down and gpio-keys enumerate.
  Physical key events have not been retested this round.
- `/proc/mounts` shows only RAM/pseudo filesystems; no userdata mount. The
  existing guarded logger briefly mounts the test ESP for diagnostics.
- v22 readback of `/dev/sde9` matched original boot SHA256
  `fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`.
- v23 repeated that readback at 247 seconds uptime with the same hash.
  Full dmesg was transferred with end-to-end SHA256 verification (45,524 bytes).
- The community `reboot_bootloader.c` standard RESTART2 syscall entered
  Fastboot from Linux successfully, avoiding manual button use for that cycle.

## Artifacts

Directory: `out/candidate-v23-gpu/`. Do not mix with v19/v20 UEFI.

- boot SHA256: `9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a`
- patch SHA256: `5071bcc78423b7a5663b637a6db579395e0c254657c886ce3af1363387180475`
- Evidence: `flash-boot.log`, `flash-patch.log`, `live-gpu.txt`,
  `submit-result.txt`, `SHA256SUMS`.
- Build: `python3 scripts/build-gpu-test.py --separate-gpu --upstream-sqe` in
  WSL after extracting/staging the recorded firmware. Regenerated initramfs
  timestamps can change the image hash; use the recorded tested pair.

The menu still uses the known v18 AutoReturn path; it restores original boot
while UEFI starts. It is not a persistent dual-boot solution. A normal reboot
returns to HarmonyOS; subsequent Linux boot requires installing the UEFI boot
again. Audio/SmartPA and Mesa desktop acceleration remain separate next steps.
