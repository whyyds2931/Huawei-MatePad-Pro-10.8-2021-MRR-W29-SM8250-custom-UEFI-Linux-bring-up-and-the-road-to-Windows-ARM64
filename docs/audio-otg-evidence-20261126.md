# Audio and OTG evidence — 2026-11-26

## Audio baseline

The installed `mic4-otg10` kernel remains the verified Image with SHA256
`358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc`.
On a clean runtime check, `aplay -D hw:0,0 -f S16_LE -c 4 -r 48000` opened
MultiMedia1, configured the Primary TDM path, returned `DEVICE_START ret=0`,
and all four AW882xx amplifiers reported `start success`. The PCM reached
DRAINING and closed normally; this is evidence that the audio path is alive,
not proof that every physical speaker was heard.

The same log shows the SLPI handover IRQ (IRQ 161) rising about every 200 ms.
The current installed Image predates the source workaround, so the repeated
`Handover signaled, but it already happened` messages are expected. They are
kept separate from the audio result until a kernel containing the scoped fix
is built and tested.

## Scoped source experiment (not installed)

Superseded on 2026-11-26 by the SMP2P history-reset diagnosis. Do not ship the
stale-handover masking experiment as the fix; see
`patches/smp2p-reset-history-only-on-ssr.patch` and
[the live evidence](freeze-slpi-audit-20261126.md).

`patches/q6v5-slpi-stale-handover.patch` records the existing IRQ-depth fix and
scopes stale-edge masking to `qcom,sm8250-slpi-pas`. The ADSP path retains the
stock one-shot behavior. The changed `qcom_q6v5.o` compiles successfully in
the WSL incremental build tree; no candidate has been flashed from this patch.
Repeated SLPI handovers also occur in earlier working-audio logs, so a causal
link to audio failure has not been established. The IRQ masking experiment
requires lifecycle/race review before it can be considered a kernel fix.

## OTG collection

`scripts/otg-live-diag.sh` is a read-only collector. It records Type-C roles,
USB role/UDC state, USB devices, GPIO100/114/162, the protected VBUS regulator,
and recent kernel messages without changing role or enabling VBUS.

Wi-Fi SSH was established on the user's requested network, initially at
192.168.1.173 and, after a recovery reboot, at 192.168.1.174. Live OTG evidence
identified an inverted RT6160 power-good bit, unintended PM8150B hardware
boost control, and a USB serial login blocking gadget teardown. External
module and rootfs corrections are installed and tested; see
[OTG12 evidence](otg12-runtime-20261126.md) for physical mouse/disk results,
the separate test-induced Type-C unbind Oops, and exact limitations.
