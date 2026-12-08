# Firefox resize lag and rejected compositor experiment — 2026-12-06

## Scope and current status

The user confirmed the Dolphin/Breeze fix, but Firefox on a Bilibili page still
lags during window-edge resizing whether video is playing or paused. The user
later clarified that the principal remaining trigger is **window resizing**.
Do not interpret this as a demonstrated video-decoder or ordinary scrolling bug.

Firefox resize lag is **not yet accepted as fixed**. The earlier experiment that
combined forced native compositing with `gfx.webrender.layer-compositor=false`
failed real use and caused two Firefox crashes; that combination remains
rejected. The separate `widget.wayland.vsync.enabled=false` experiment was also
rejected by the user and reverted. An isolated test of only
`gfx.webrender.compositor.force-enabled=true` completed without a crash and
improved buffer updates from 46 to 76; that single preference is now applied to
the main profile as a reversible candidate and still needs real page feedback.

Current desktop retains the accepted `KDE/widgetStyle=Breeze` change from
`resize-lag-fix-20261205.md`. No kernel, recovery, audio, touch or power-management
configuration was changed in this Firefox investigation.

## Corrected rendering diagnosis

Firefox 160.0.1-1 is running native Wayland. The parent process loads
`libgallium-26.2.7-arch1.1.so` and Mesa EGL, with Renderer, WRRenderBackend and
Gallium driver threads. A fresh visible diagnostic instance queried through
Firefox's own `Troubleshoot.snapshot()` reports:

- `windowLayerManagerType=WebRender`;
- `numAcceleratedWindows=1`, `adapterDescription=FD650`, `driverVendor=mesa/msm`;
- `windowProtocol=wayland`, target frame rate 60, device pixel ratio 2;
- HW_COMPOSITING, OPENGL_COMPOSITING and WEBRENDER available;
- WEBRENDER_COMPOSITOR blocklisted by the default graphics policy;
- partial present and Mesa threading available;
- H264/HEVC/VP9 hardware decoding *capability* reported, AV1 hardware decoding
  unavailable. This is capability reporting, not evidence that Bilibili was
  actively using a hardware decoder.

The older deduction “no separate GPU process means software WebRender” was
incorrect. Mesa's consolidated Gallium library also means checking only for
`msm_dri.so` in process maps is insufficient. Do not force software-to-hardware
preferences on the assumption that this Firefox is using SWGL.

## Controls before changing browser configuration

Same main Firefox PID 19920, 900×550 logical-size baseline, ±70 px, 240 resize
requests at nominal 16 ms:

| Trial | Geometry updates | Duration | Disposition |
| --- | ---: | ---: | --- |
| Baseline | 68 | 3921 ms | Reference |
| Main renderer/scene/backend threads on CPUs 4–7 | 84 | 3948 ms | Modest improvement; affinities restored |
| Baseline after affinity restoration | 68 | 3918 ms | Confirms reversible comparison |
| GPU minimum temporarily 670 MHz | 69 | 3978 ms | No useful improvement; minimum restored to 305 MHz |
| Entire browser process tree on CPUs 4–7 | 84 | 3973 ms | No further benefit; all affinities restored |

A later temporary CPU performance-governor trial completed 94 updates in
3841 ms on the restored browser. It used a later session state and is not an
exact same-page A/B. All policies were restored to schedutil. No affinity daemon
or permanent frequency lock was installed.

## Rejected native-compositor combination — do not deploy

These two settings were tested together:

```js
user_pref("gfx.webrender.compositor.force-enabled", true);
user_pref("gfx.webrender.layer-compositor", false);
```

A synthetic responsive page improved from 58/62 geometry updates to 103/105.
The actual restored browser measured 135 versus the earlier 68. However, the
user reported no useful improvement/new errors, and Firefox then crashed twice:

- 2026-12-05 23:58:11, PID 38015, SIGSEGV;
- 2026-12-05 23:58:50, PID 39717, SIGSEGV.

Both stacks include the same `libxul.so + 0x6e2c4b0` offset. These are browser
crashes, not a kernel or KWin crash. KWin PID 1022 stayed alive; no new GPU
hang/reset/context fault was found. The exact crashing source function is not
resolved because the installed libxul lacks usable symbols in the captured stack.

Both preferences were removed from the real profile's user.js and prefs.js.
The experiment's empty user.js was removed after archiving it. Latest recovery
data restored **5 tabs**, then the default renderer ran at PID 41887 for at least
7m40s without a new crash (audit at 2026-12-06 00:08:22).

Original/rejected configurations and session data are retained at:

`/home/mrr/.local/state/mrr-firefox-render/backup-2z3vnj1y/`

Important restart lesson: SIGTERM did not create a clean sessionstore file in
this build. The first restart required validating and restoring recovery JSONLZ4.
The later restart used KWin's `Window.closeWindow()` for the normal browser close
path, which produced a clean sessionstore. Prefer normal window close, verify
exit and session preservation; do not repeat SIGTERM and assume clean shutdown.

## Single compositor-force candidate (2026-12-06)

An isolated Wayland profile with only:

```js
user_pref("gfx.webrender.compositor.force-enabled", true);
```

completed interactive resize without a new crash. Buffer/geometry changes rose
from 46 to 76 over the same 4.1-second run, and p95 buffer spacing fell from
about 145 ms to 99 ms. The rejected `gfx.webrender.layer-compositor=false`
preference was not used. The main profile now has the single preference in
`user.js`; its pre-change `prefs.js` and `user.js` are backed up under
`/home/mrr/.local/state/mrr-firefox-render/force-only-backup-20261206/`.
This is still a candidate until the user checks a real Bilibili resize. Remove
the line from `user.js` and restart Firefox to roll back.

## Internal profile and remaining evidence

A dedicated Firefox profile with a synthetic responsive grid captured a Gecko
profile. It did not attach remote debugging to the user's browser. Representative
markers, from the instrumented test (not an uninstrumented FPS measurement):

- content `Reflow (interruptible)` p95 ~21.65 ms;
- parent `DoFlushPendingNotifications` p95 ~41.46 ms;
- Renderer `Composite #1` p95 ~24.52 ms;
- `CONTENT_FULL_PAINT_TIME` p95 ~13.18 ms;
- `ContentPaint Payload Presented` p95 ~74.60 ms.

This points to a mix of reflow, rendering and submission/scheduling delays.
It does not prove a single root cause. The profiler's setup, settling and
collection intervals are included; GC/profile-collection outliers must not be
misrepresented as resize-only samples. Marker phase 2/3 start/end pairs must be
matched; simply subtracting their unused zero fields produces absurd durations.

Turning partial present off (`gfx.webrender.max-partial-present-rects=0`) in the
isolated instance gave 64 updates and worse long-frame metrics. It was not applied
to the real profile.

## Rejected refresh-timing candidate

Keeping the default compositor, the isolated test changed only
`widget.wayland.vsync.enabled=false` relative to the baseline. This selects
Firefox's timer-based refresh source instead of Wayland frame-callback timing;
it does not disable KWin's display synchronization or hardware WebRender.

| Same synthetic page | Geometry updates | Recorded frame-time mean | Recorded p95 | Intervals >33.4 ms |
| --- | ---: | ---: | ---: | ---: |
| Default run 1 | 58 | 32.72 ms | 60.53 ms | 60 |
| Default run 2 | 62 | 31.83 ms | 70.00 ms | 53 |
| Timer refresh run 1 | 75 | 21.54 ms | 28.78 ms | 11 |
| Timer refresh run 2 | 76 | 22.36 ms | 30.95 ms | 12 |

The frame-time recording spans wake/settle/restore as well as resize. Geometry
updates and browser frame-time records are not physical display FPS. The actual
Bilibili browser after applying this candidate recorded 74 updates in 3949 ms;
therefore the real-page geometry-throughput gain is small and subjective
acceptance remains necessary.

Former trial profile (override now removed):
`/home/mrr/.config/mozilla/firefox/32jdde51.default-release/user.js`

```js
user_pref("widget.wayland.vsync.enabled", false);
```

Backup before this trial:
`/home/mrr/.local/state/mrr-firefox-render/timer-backup-aw5291o1/`

The clean pre-restart session is saved there as `sessionstore-clean.jsonlz4`.
Main PID after applying was 52554. Native-compositor overrides remain absent.
The timer candidate has **not** been baked into the project default or any full
image. After the user reported no improvement it was removed from user.js and
prefs.js with Firefox normally closed; the clean session was restored. Revert
backup: `/home/mrr/.local/state/mrr-firefox-render/timer-revert-zvdbswhp/`.
Evidence: `logs/firefox-timer-revert-20261206.txt`.

## Actual interactive resize investigation

The earlier benchmark assigned `frameGeometry` directly. That does **not** enter
KWin's interactive resize state and must not be treated as equivalent to dragging
an edge. `scripts/benchmark-mrr-interactive-resize.py` now calls
`workspace.slotWindowResize()`, verifies the interactive-start signal, injects
relative motion through a temporary uinput device, ends resizing, restores the
window geometry, and destroys the device. It records step, geometry and buffer
signals; none of these is physical display FPS.

The real Firefox window (PID 59455) recorded 43 and 48 geometry changes in about
4.1 seconds, with p95 inter-update gaps of 148 and 122 ms. The isolated synthetic
page also recorded 47 changes / p95 134 ms. XWayland was worse (20 changes / p95
477 ms) and was stopped without deployment. Software WebRender gave 79 changes
but still p95 88 ms; it is diagnostic only, not an accepted replacement for GPU
rendering. Every isolated test unit is stopped after the experiment.

Wayland protocol capture shows two surfaces: the GPU-rendered browser subsurface
and the GTK parent surface. The parent repeatedly allocates CPU shm buffers for
decorations/shadow with 45 logical px extra extent on each edge. GTK's geometry
commits and the browser subsurface rendering occur at different times. This is
a lead for controlled decoration/shadow testing, not yet a proven root cause.

Further controls did not solve the problem: Adwaita GTK theme gave 57 updates /
p95 110 ms; removing shadow CSS gave 60 / p95 123 ms; system decorations gave
60 / p95 125 ms. An **about:blank** page also gave 58 / p95 133 ms. Thus a heavy
Bilibili page is not required for the stall. These controls were not deployed.

### Display-side resize preview trial (enabled 2026-12-06, awaiting user feedback)

The user subsequently paused this investigation to discuss dynamic storage and
HarmonyOS coexistence. No subjective acceptance of the preview was received.
The effect is now loaded in the current session and enabled for future logins;
it remains an unaccepted workaround until the user tests it.

The local effect package `config/desktop/kwin-effects/mrr-smooth-resize` uses
KWin's supported `Effect.Size` and `Effect.Translation` to display the current
Firefox texture at the requested interactive size. It updates the correction
when a client buffer changes and cancels all transforms when resizing finishes,
is cancelled, or the window closes. Only Firefox normal-window interactive
resizing is affected. Client geometry, rendering preferences, playback, and
system governors remain unchanged. Text can stretch briefly during a drag;
this does **not** make the browser's layout/rendering pipeline faster.

The package is installed at `/home/mrr/.local/share/kwin/effects/mrr-smooth-resize`
and loaded via `/Effects loadEffect`; KWin reported `isEffectLoaded=true`, and
`mrr-smooth-resizeEnabled=true` was written for future logins. The trial logged
209 requested-size preview updates while the
client produced 48 geometry updates over 4087 ms. These are callbacks, **not a
measurement of displayed FPS or user acceptance**. No new KWin script error or
coredump was found, and real Firefox PID 59455 / KWin PID 1022 stayed alive.
Temporary input devices and isolated Firefox test instances were cleaned up.

The user has been asked to test the actual Bilibili window. Do not record this
as an accepted full fix without their response. The separate script
`scripts/apply-mrr-firefox-resize-preview.sh disable` unloads it and removes its
enabled setting. It
does not overwrite the default Breeze fix or apply rejected graphics settings.

## Evidence

- `logs/firefox-gfx-probe-20261205.txt`, `firefox-gfx-prefs-20261205.txt`.
- `logs/lag-firefox-*.json`: geometry/control results.
- `logs/firefox-synthetic-*-20261205.txt`, `firefox-synthetic-*-20261206.txt`.
- `logs/firefox-regression-warning-20261205.txt`: two rejected-path crashes.
- `logs/firefox-rollback-20261205.txt`, `firefox-rollback-audit-20261206.txt`.
- `logs/ff-cpu-profile.json`, `firefox-profile-summary-20261206.txt`.
- `logs/firefox-timer-apply-20261206.txt`.

The reusable KWin benchmark now supports `--app firefox --pid PID` and excludes
non-normal popup windows. `firefox-timer-applied1` is invalid: an open Firefox
popup was selected and lacked the geometry signal. The corrected run is
`firefox-timer-applied2`. Earlier normal-window trials are not affected.
