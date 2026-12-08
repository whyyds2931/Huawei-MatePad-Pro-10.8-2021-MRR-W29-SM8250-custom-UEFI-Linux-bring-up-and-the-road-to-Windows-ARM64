# Window resize lag: measured application-style fix (2026-12-05)

## Current result

Applied `KDE/widgetStyle=Breeze` to the running restored system and to the
project's desktop defaults. The original Dolphin process accepted KDE's live
style-change notification; no desktop restart or firmware flash was needed.
Two final runs completed 128 and 126 geometry changes, compared with 22 in the
foreground Darkly control. The user then tested file-manager/system-settings
resizing and confirmed: **“明显流畅了，拖影基本消失”**. This is a measured and
user-confirmed improvement, not a claim of 60 FPS everywhere.

The user clarified the symptom: primarily resizing a window, with the apparent
trail disappearing when resizing stops.

Follow-up: Firefox/Bilibili resizing remains a separate unresolved issue. See
`firefox-resize-investigation-20261206.md`. The accepted Breeze result does not
cover Firefox, and a later native-compositor experiment was rejected after crashes.

## Latest system and baseline

See `restore-latest-20261205.md`: accepted v12 kernel/DTB plus the actual
2026-12-01 exported root filesystem, restored on 2026-12-05. This run connected
over Wi-Fi at `192.168.1.222`; Windows enumerated COM30.

- Kernel `7.2.0-g9814fb2a88ea-dirty`; KWin 6.8.3, Qt 6.12.0, Mesa 26.2.7.
- KWin uses OpenGL ES / freedreno FD650, native DSI, 60 Hz, scale 2.
- All CPU policies use schedutil; GPU uses simple_ondemand, 50 ms polling,
  305–670 MHz. The old GPU tuning service is absent.
- About 5 GB memory available; direct reclaim and allocation stall counters 0.
  No swap was added because this run has no evidence of memory pressure.
- No GPU fault, hang, reset or flip timeout was found during these tests.
- KWin PID 1022 and original Dolphin PID 1469 remained alive throughout.

## Evidence and correction to the older diagnosis

The 2026-11-27 timer benchmark measured how often a script *requested* a new
size. It did not count actual geometry updates or presented frames. Its
16–19 ms timer interval therefore did not establish the client update rate.
The old Darkly/Breeze comparison changed **KWin window decorations**, not the
**application widget style**. It did not rule out Darkly's application painting.

The new benchmark counts `frameGeometryChanged` as well as timer delivery.
During the slow run, Dolphin's main thread was in:

```text
QLatch::waitInternal
QtGui raster painting
QRasterPaintEngine::fillRect
QPainter::fillRect
darkly6.so application event filter
QWidget paint event / recursive widget drawing
```

Several Qt pooled workers were active inside QtGui. This supports expensive
client-side raster painting/synchronization in the current Darkly configuration.
It does not identify a particular Darkly source line or prove that all Darkly
configurations behave this way.

## Controlled comparisons

900×550 logical base size, ±70 pixels, 240 requested steps, nominal 16 ms
timer. Foreground runs wake DPMS before measuring. Geometry updates are a
client/compositor progress proxy, **not measured physical presentation FPS**.
CPU ticks cover the entire sampling interval, including setup/settling.

| Configuration | Requested steps duration | Geometry changes | Timer p95 | Timer gaps >25 ms | Dolphin CPU ticks |
| --- | ---: | ---: | ---: | ---: | ---: |
| Original Darkly, foreground | 4451 ms | 22 | 37 ms | 32 | 750 |
| Darkly, opacity values set to 100 in isolated config | 4405 ms | 31 | 35 ms | 35 | 721 |
| Darkly, `QT_NO_GUI_THREADPOOL=1`, isolated process | 4066 ms | 70 | 26 ms | 12 | 402 |
| Breeze, isolated process | 3988 ms | 116 | 22 ms | 6 | 406 |
| Breeze + no GUI threadpool, isolated process, run 1 | 3989 ms | 124 | 23 ms | 8 | 372 |
| Breeze + no GUI threadpool, isolated process, run 2 | 3997 ms | 124 | 22 ms | 5 | 374 |
| Breeze applied to original Dolphin, run 1 | 3917 ms | 128 | 21 ms | 5 | 387 |
| Breeze applied to original Dolphin, run 2 | 3915 ms | 126 | 23 ms | 8 | 386 |

The original process went from about 4.9 to 32 geometry updates per second.
This is a substantial improvement, but it still does not establish 60 FPS
client redraw or resolve every application's separate bottlenecks.

An earlier blur-only A/B produced 17–19 geometry changes in roughly 4.2 s,
with no meaningful improvement. Blur was reloaded. Opacity-only and threadpool
changes were isolated to temporary test processes/configuration and not applied
globally. All temporary Dolphin services were stopped afterward.

Two runs named `foreground-darkly` and `foreground-breeze` happened after the
screen powered off: both recorded zero geometry updates. They are **invalid**
and excluded. The benchmark now wakes DPMS and rejects zero-update results.
`stack-diagnostic` included a debugger stack capture and is not a timing control.

## Applied change, persistence and rollback

- Live: `/home/mrr/.config/kdeglobals`, `[KDE] widgetStyle=Breeze`.
- Original backup:
  `/home/mrr/.local/state/mrr-desktop-resize/backup-GZDq7kKn/kdeglobals`.
- Reapply: `scripts/apply-mrr-desktop-resize-fix.sh` (run on the device).
- Future rootfs default: `config/desktop/kdeglobals-mrr`.
- Darkly color palette, Darkly window decorations, icons and blur are retained.
- No permanent `QT_NO_GUI_THREADPOOL`, renderer override, frequency lock,
  realtime scheduler change or swap change was added.
- Kernel/recovery and offline full-system backup images were not rebuilt.
  Restoring the old rootfs export still requires reapplying this small fix.

To undo only this change as desktop user mrr, avoiding overwriting other settings:

```sh
kwriteconfig6 --file kdeglobals --group KDE --key widgetStyle Darkly
dbus-send --session --type=signal /KGlobalSettings \
  org.kde.KGlobalSettings.notifyChange int32:2 int32:0
```

KWin's existing realtime-priority warnings were left unchanged: the improvement
occurred in the same KWin process without scheduling changes. The earlier
`GL_FRAMEBUFFER_INCOMPLETE_ATTACHMENT` message did not recur during these tests;
there is insufficient evidence to assign it as the cause of the resize stalls.
Firefox-specific software rendering has not been retested in this run.

## Reproduction and logs

Run on the device with an unlocked, visible Dolphin window:

```sh
python3 benchmark-mrr-window-resize.py --mode resize --pid DOLPHIN_PID --label comparison
```

- `scripts/benchmark-mrr-window-resize.py`: repeatable timing/geometry benchmark.
- `logs/lag-baseline-20261205.txt`, `logs/lag-session-20261205.txt`: live baseline.
- `logs/lag-dolphin-stack-20261205.txt`: sampled client stack.
- `logs/lag-awake-darkly.json`, `logs/lag-awake-breeze.json`,
  `logs/lag-awake-opaque.json`, `logs/lag-awake-single.json`: foreground controls.
- `logs/lag-breeze-single1.json`, `logs/lag-breeze-single2.json`: threadpool control.
- `logs/lag-applied-original1.json`, `logs/lag-applied-original2.json`: live fix.
