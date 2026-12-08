# Consolidated v12 USB dual-role final record (2026-11-30)

## Status

`consolidated-v12-usb-dual-probe60` is the current installed stable recovery.
The user confirmed that USB is fixed and requested no further peripheral
enumeration test.  Do not claim that a separate mouse/U-disk matrix was run
for this acceptance; the confirmation was a direct device-side observation.

Only `recovery_vbmeta` and `recovery` were flashed, followed by
`fastboot reboot recovery`.  No `super`, `userdata`, `boot`, or patch
partition was written.

## Root cause and fix

V11 correctly enabled DWC3 dual-role, Type-C and the USB role switch, but the
extra initialization work moved the MSM display subsystem past the kernel's
10-second deferred-probe deadline.  The previous boot journal showed:

```text
msm-mdss ae00000.display-subsystem: deferred probe timeout, ignoring dependency
msm-mdss ae00000.display-subsystem: probe with driver msm-mdss failed with error -110
```

The system then remained on simpledrm (`Unknown-1`) instead of switching to
the real MSM DPU/DSI output, producing a physical black screen.

V12 retains the v11 dual-role change and changes only the deferred-probe
timeout from 10 to 60 seconds:

```diff
-CONFIG_DRIVER_DEFERRED_PROBE_TIMEOUT=10
+CONFIG_DRIVER_DEFERRED_PROBE_TIMEOUT=60
-CONFIG_USB_DWC3_GADGET=y
-# CONFIG_USB_DWC3_DUAL_ROLE is not set
+# CONFIG_USB_DWC3_GADGET is not set
+CONFIG_USB_DWC3_DUAL_ROLE=y
```

On the first v12 boot, MSM DPU initialized at about 18.6 seconds and replaced
simpledrm successfully:

```text
[   18.612704] [drm:dpu_kms_hw_init:1168] dpu hardware revision:0x60000000
[   18.630588] [drm] Initialized msm 1.13.0 for ae01000.display-controller on minor 1
[   18.978029] msm_dpu ae01000.display-controller: [drm] fb0: msmdrmfb frame buffer device
```

## Runtime verification

Verified before accepting v12:

- kernel `7.2.0-g9814fb2a88ea-dirty`;
- `CONFIG_USB_DWC3_DUAL_ROLE=y` and gadget-only mode disabled;
- `/sys/class/typec/port0` and `port0-partner` present;
- `/sys/class/usb_role/a600000.usb-role-switch/role` present with
  `host [device]` choices;
- xHCI platform driver built and available;
- while connected to the PC, the negotiated state was correctly
  `device/sink`, UDC `configured`, `high-speed`;
- COM27 remained available;
- MSM `card1-DSI-1` was `connected` and Plasma/KWin were running;
- systemd `running`, `/dev/loop0` ext4 read-write;
- audio route, microphone route, touch and sensor services active;
- GT7382 touch present and the existing audio/backlight baseline retained;
- Wi-Fi SSH control established at the runtime address `192.168.1.123`.

The one-time rollback guard was corrected to require all three conditions:

```text
udc=1 dsi=1 plasma=1
```

The guard completed successfully and became inactive.  It no longer checks
the intentionally masked `display-manager.service`; it checks the real DSI
connector plus KWin and Plasma processes.

## Artifacts

The H: workspace ran out of space during the final 96 MiB image write, so the
complete v12 flash output is stored at:

```text
E:\matepad-linux-build\arch-flash-consolidated-v12-usb-dual-probe60
```

Hashes:

```text
7e9947b9c92031039df613a5fad92e86558bdd76fbcc3d4cba9d395979c22df6  Image.gz
1865fe4bbf1032e5c9359f537cca124cf60d8cc94e4d46cac505d7712f7f3e73  ramdisk.img
6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1  board.dtb
73c3f7e41ed51029daedf5af31c65e03ce0b8957ef28a2a5d28fd2f6157a9cf9  recovery-consolidated-v12-usb-dual-probe60.img
fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58  recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img
```

Reproducible sources and evidence:

- `scripts/build-consolidated-v12-usb-dual-probe60.py`
- `scripts/mrr-usb9-fallback.sh`
- `logs/v11-previous-boot-full-focus.txt`
- `logs/v12-first-boot-focused.txt`
- `logs/v12-guard-final.txt`
- `logs/v12-dual-role-capabilities.txt`
- `logs/v12-ssh-key-install.txt`

## Acceptance boundary

The user explicitly confirmed that USB is fixed and declined further testing.
The kernel, role-switch, Type-C, xHCI availability, display, COM and rollback
checks above are recorded.  A separately documented mouse/U-disk simultaneous
enumeration and fast-charge protocol matrix was not performed in this final
acceptance step.

