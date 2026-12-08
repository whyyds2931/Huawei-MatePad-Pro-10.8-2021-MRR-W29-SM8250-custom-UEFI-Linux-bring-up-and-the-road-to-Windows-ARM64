# Desktop freeze / stale SLPI handover fix — 2026-11-25

> **Superseded diagnosis, 2026-11-26.** The causal claim and permanent-fix
> claim below were not established. Stopping SLPI only demonstrated the source
> of the messages. Live SMEM sampling and source review now identify an
> unconditional SMP2P edge-history reset as the duplicate IRQ cause. Historical
> freeze logs also show SDDM starting another greeter on the occupied tty1,
> KWin EACCESS and loss of display outputs. OTG11 was rolled back. See
> [current investigation](freeze-slpi-audit-20261126.md). Retain the following
> as historical actions/results, not current repair guidance.

## Diagnosis

The flashed `mic4-otg10` system was not deadlocked: COM27 serial, Linux uptime, systemd, KWin, Plasma, DRM and backlight were alive. The freeze symptom was caused by `5c00000.remoteproc` (SLPI) repeatedly asserting its SMP2P `handover` interrupt about every 200 ms after the first handover. The interrupt counter climbed continuously and the kernel logged `Handover signaled, but it already happened` for minutes.

A live test stopped only `remoteproc0` (`slpi`); the flood stopped immediately, confirming the cause. ADSP/audio was not affected.

## Permanent fix

`linux/drivers/remoteproc/qcom_q6v5.c` now masks a stale duplicate handover IRQ with `disable_irq_nosync()` after the first handover and emits one rate-limited warning. `qcom_q6v5.h` tracks the mask, and prepare/unprepare balance the IRQ depth so a later remoteproc restart re-enables it correctly. SLPI remains enabled; this is not the emergency DT-disable workaround.

## Flashed package

- Package: `C:\Users\聆语\matepad-otg11\mic4-otg11`
- Recovery SHA256: `dd97cb1daf0db0db78f7c39917b0d78c48544badf3307cd6f83d2aa854ac3ba`
- Recovery vbmeta SHA256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- Kernel SHA256: `954de2bccc9d5a116b029faef7bbae9fffcb2114b51d73f081854ce8eb7046c8`
- DTB SHA256: `f55d3d846f4b379c18f730c488f5e4fdf94b435cbf83dbe617d740861dace7e4`
- Initramfs SHA256: `5a769c71dfd8e3ac68172ad0ef6fe631eaffcf59dcde801e9cd61eee6a05847`
- Flash script: `scripts/flash-otg11.ps1`

## Post-flash evidence

- Boot ID: `e7ecd25e-0770-4981-aa60-e6f423f5bfb9`
- `slpi` and `adsp`: `running`
- KWin, Plasma and SDDM: active
- DSI-1: connected; backlight actual brightness: `183`
- Serial, power-key and touch input devices enumerate
- After 20 seconds, SLPI and ADSP handover IRQ counters stayed at `2`; no repeated handover flood, Oops, panic or blocked-task messages
- Charger, OTG and RT8979 services: active; no failed systemd units

The physical power-key wake and touch response should be checked once on the tablet; the kernel input path is present and the prior online stop test restored the desktop without rebooting.
