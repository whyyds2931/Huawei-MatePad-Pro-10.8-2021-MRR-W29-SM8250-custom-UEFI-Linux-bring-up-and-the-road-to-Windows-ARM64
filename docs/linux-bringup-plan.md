# MRR-W29 Linux bring-up plan

This port borrows the **SoC-level** lessons from `dagu-mainline-linux`, not its
board description. Both tablets use SM8250/Adreno 650/QCA6390, so the following
parts are reusable: arm64 VA_BITS=39, no KVM, built-in UFS/QMP PHY/USB/GENI,
QCA6390 ath11k, pstore, CPUFreq, and TSENS. The first boot profile omits the QCOM watchdog driver as a diagnostic
experiment. This does not disable a watchdog already armed by firmware;
its hand-off still needs device logs. The dagu-specific
L81A dual-DPHY panel, Himax touch controller, CS35L41 amplifiers, BQ27Z561
battery pair, camera sensors, and Xiaomi charging policy are deliberately not
copied.

## Boot profiles

`sm8250-huawei-mrr-w29-bringup.dtb` is the first profile to flash. It keeps the
UEFI `simple-framebuffer` visible and probes UFS, USB, power-key/volume-key, and
UART. It disables remoteproc, GPU, camera, audio, the panel, and vendor GTX8
touch
until firmware and live-device traces from this MRR-W29 are staged.

The full `sm8250-huawei-mrr-w29.dtb` is the integration profile. It still contains unverified inherited power rails, audio and camera
topology; do not treat it as a hardware-validated integration profile. Huawei's released MRR/W29_VA
overlay identifies an AUO OTM1901A 10.8-inch video panel and Goodix GTX8 touch
on QUP I2C (reset GPIO 38, IRQ GPIO 39). The panel and touch remain disabled
until native Linux bindings are ready.

## Evidence gates

1. **M1 — early console:** Linux `Image` is accepted by SimpleInit and prints
   the SM8250/GENI early console without an immediate watchdog reset.
2. **M2 — storage:** `ufs-qcom` enumerates the internal UFS and the initramfs can
   read a known file. Only after this gate should the payload write its own
   logs or automate reboot cycles.
3. **M3 — display/touch:** switch from the bring-up DTB to the full DTB, then
   implement and enable the AUO panel and GTX8 I2C driver one at a time.
4. **M4 — peripherals:** stage Huawei DSP/GPU/audio/camera blobs and enable each
   subsystem independently. A failed probe must be attributable to one change.

The repository does not claim any of M1–M4 as hardware-verified yet. The
existing Alpine virt shell result proves the UEFI hand-off and framebuffer
path, but it does not prove the SM8250 kernel's clocks, UFS, or peripherals.
