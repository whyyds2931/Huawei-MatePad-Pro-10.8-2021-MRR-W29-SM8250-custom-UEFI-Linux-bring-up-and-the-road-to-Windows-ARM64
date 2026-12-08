# Screen freeze and duplicate SLPI notifications — 2026-11-26

Update: mic4-smp2p13 has now been flashed and runtime-verified. See
`smp2p13-flash-20261126.md`. The text below preserves the pre-flash investigation.

Current tablet: mic4-otg10 + OTG12 external modules, boot ID
`22fe5674-0769-420b-9c24-9fcbdfdab766`, SSH 192.168.1.174. This investigation
did not flash a kernel, stop SLPI, mask its IRQs, or restart the display manager.

## SLPI: evidence-backed source defect

`qcom_smp2p_check_ssr()` calculates whether the remote restart flag changed,
but unconditionally clears every inbound entry's `last_value` whenever SSR
acknowledgement is enabled. The following notify handler XORs the incoming
value with this zero, so already-asserted ready/handover bits are delivered as
new rising edges on every ordinary notification.

Read-only SMEM measurement (`drivers/mrr-smp2p-snapshot.c`): remote PID 3,
inbound item 481, size 340, version 1, `slave-kernel=0x00000006`, restart
flags=0. Sixty samples at 50 ms intervals saw no change. During about 3.3 s,
the parent interrupt and both ready/handover counters each advanced by 17;
fatal and stop counters stayed zero. This matches the source bug and does
not support the earlier assertion that SLPI keeps reasserting the handover
bit. Sensor service and SLPI/ADSP remain running.

Fix: return before clearing history when `restart == false`. A real SSR
still clears history and sends the acknowledgement. The patch is
`patches/smp2p-reset-history-only-on-ssr.patch`, applied to both
`linux/drivers/soc/qcom/smp2p.c` and the active WSL source
`/home/whyyds/matepad-linux-kernel/drivers/soc/qcom/smp2p.c`.
The WSL incremental build of `drivers/soc/qcom/smp2p.o` passed.

**Not installed in the running kernel.** Duplicate messages therefore still
occur. Before any full kernel build/flash, isolate this small change from
the abandoned q6v5 masking experiment and other OTG11 cache/source changes.
The existing WSL Image is not the verified mic4 Image. Do not label an
incremental whole-kernel relink as containing only this fix without an audit.

The temporary snapshot module was unloaded after collection and was not
installed as a boot service. It only reads SMEM, never changes state or IRQs.
Evidence: `logs/slpi-smem-snapshot-20261126.txt`.

## Screen freeze: stronger evidence of a display session collision

Historical boot: `3f61ff723dba47b699d48f23031147a1`. Historical RTC dates are
from the log and are not the date of this investigation.

At logged 2026-11-13 09:34:42:

1. SDDM adds another display and says `Using VT 1`, while the existing mrr
   Plasma session is already on tty1.
2. logind creates the SDDM greeter session c1.
3. Existing KWin logs `Atomic commit failed: EACCESS`; desktop applications
   simultaneously log `There are no outputs - creating placeholder screen`.
4. SDDM helper cannot take control of `/dev/tty1` owned by mrr, reports
   `Operation not permitted`, and exits with `HELPER_TTY_ERROR`.
5. The system continues receiving short power-key events at 09:35:17–30.
   Later freeze captures show live serial, about 97% idle CPU, and live
   KWin/Plasma processes; these do not establish an entire-machine deadlock.

This sequence strongly points to a session/VT ownership conflict for that
incident. It does not establish what requested the new greeter, nor prove
that all historical freezes had the same cause. No GPU timeout, hung-task
or touch-transfer failure was found in that boot's targeted kernel search.

Current SDDM is 0.21.0-7, KWin 6.8.3-1. SDDM's installed documentation says
MinimumVT was removed in 0.20; adding that setting is not a valid repair.
Further repair must address free-VT allocation/session ownership and
verify the greeter transition, rather than disabling SLPI or lockscreen.
Evidence: `logs/freeze-session-conflict-20261126.txt`.

## Current runtime checks

- No failed systemd units; mrr desktop session Active=yes, tty1.
- KWin D-Bus ping responds; DSI-1 enabled, connected, 1600x2560@60.
- Two ordinary DPMS off/on cycles passed: Off / bl_power=4 / brightness=0,
  then On / bl_power=0 / brightness=292. Boot ID unchanged, lock preserved.
- SLPI duplicate notifications continued during successful display cycles,
  so their presence alone does not imply the display is frozen.
- No system suspend, injected touch, greeter restart, or driver unbind was
  used in this test. This is not a long-duration intermittent-freeze signoff.
- Startup DSI clock disable/unprepare warnings remain an additional recorded
  item, without evidence yet that they caused the historical freeze.

Test: `scripts/check-display-dpms.py`.
Results: `logs/display-dpms-audit-20261126.txt`.
