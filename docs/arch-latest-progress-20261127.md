# Arch latest progress (2026-11-27)

## Current device state

The `v30-archboot-uuidfix3` recovery was flashed to `recovery` and
`recovery_vbmeta`, then booted with `fastboot reboot recovery`. The device now
reaches the installed Arch image automatically:

- PID 1 is `systemd`.
- Kernel is `7.2.0+`.
- `/etc/mrr-arch-image` is present and the Arch root is mounted.
- `graphical.target` is active.
- Userdata is mounted read-write with the UUID-fix writer.

No `super` partition was written and userdata was not formatted.

## Touchscreen root cause

The initramfs copy of `mrr_gt7382.ko` was built for `7.2.0+`, but the copy
inside the installed Arch root was the old `7.2.0-g9814fb2a88ea-dirty` build.
After `switch_root`, systemd attempted to load the old copy and the kernel
rejected it with:

```
version magic '7.2.0-g9814fb2a88ea-dirty ...' should be
'7.2.0+ SMP preempt mod_unload aarch64'
```

That left only the power/resin/gpio-key input devices. Loading the matching
module produced `input3` named `MRR-W29 GT7382 diagnostic touch`.

The matching module is SHA256
`5d7cb03573e7982359a889cd182f3706cfcd6d38aa849628773399b6f984872d`.
It is now persisted at:

```
/usr/lib/modules/7.2.0+/kernel/drivers/input/touchscreen/mrr_gt7382.ko
```

The live image also has `mrr-touch.service` and
`/usr/local/libexec/mrr-load-touch`, which load and bind the module before the
graphical target. The device currently reports `event3` for the GT7382 input.

## Build fix

`scripts/build-arch-rootfs.sh` now prefers
`out/mrr_gt7382-7.2.0plus.ko` when installing the Arch rootfs module, with the
old module only as a fallback for older builds. This prevents the mismatch
from returning when the image is rebuilt.

The current recovery artifacts are under
`out/arch-flash-arch-disp-v30-archboot-uuidfix3/` and use the matching
`7.2.0+` userdata writer as well.

## Latest all-in-one flash (2026-11-27)

The v30 kernel/DTB baseline was superseded by the validated
`mic4-smp2p13 + OTG12 + stable-v2` baseline.  The package
`out/arch-flash-latest-mic4-arch-uuidfix/` keeps that baseline's kernel, DTB
and initramfs, then replaces only the userdata UUID writer and Arch mount
helper.  This preserves the latest audio, QCA6390 Wi-Fi, brightness, suspend,
USB/OTG and sensor changes in one recovery image.

It was flashed to `recovery` and `recovery_vbmeta`, then booted through
`systemctl reboot --reboot-argument=bootloader` and `fastboot reboot recovery`.
The first boot verified:

- kernel `7.2.0-g9814fb2a88ea-dirty`, PID 1 `systemd`, Arch root on `/dev/loop0`;
- GT7382 touch as `event3`;
- NetworkManager active and `wlp1s0` present;
- audio route and radio/audio services active, with MultiMedia1/3/4 playback;
- backlight service active;
- all five sleep targets masked;
- OTG, RT8979 detector and USB serial-role services active;
- zero failed systemd units.

## 2026-11-29 consolidated-v8 update

The current device has advanced to
`out/arch-flash-consolidated-v8-audio-dual-backlight/`.  This supersedes the
package named above as the installed recovery while preserving its Arch
rootfs configuration.

The recovery fixes two regressions introduced during the later camera/super
integration: early DWC3 failure removed COM27, and an obsolete userdata F2FS
module stopped the Arch image before switch_root.  The final v8 keeps the
verified USB2 serial topology, embeds the live-tested r9 userdata module,
restores Primary TDM pinctrl for audio, and returns the panel to the verified
paired-RT8555 backlight path.

Runtime verification: PID 1 `systemd`, root `/dev/loop0` ext4 rw, Plasma/KWin
running, GT7382 input present, COM27 configured at high speed, four AW88262
amplifiers reporting `start success`, paired RT8555 registered, and zero
failed systemd units.  Exact hashes and evidence are recorded in
`docs/consolidated-v8-20261129.md`.

## 2026-11-29 v9-v11 update

V9 repaired the nested Arch ext4 image offline from initramfs and made the
mount conditional on a clean verification pass.  V10 retained that exact
ramdisk and the v8 hardware baseline, then added the conservative USB2
Type-C/role-switch DT.  V10 was the rollback baseline during the v11 trial and
has since been superseded by the accepted v12 recovery below.

V11 replaced only the kernel with a build whose sole saved configuration
delta was DWC3 gadget-only to DWC3 dual-role.  Type-C and usb-role sysfs nodes
then appeared and COM27 remained usable, but the physical display was black
despite an active Plasma/KWin session, enabled 1600x2560 output and live
backlight.  The device was restored to v10.  V11 is retained only as a failed
diagnostic candidate; full hashes and logs are in
`docs/consolidated-v9-v11-20261129.md`.

## 2026-11-30 consolidated-v12 USB final

V12 is now the installed stable recovery.  V11's black screen was traced to
the real MSM display subsystem missing the 10-second deferred-probe deadline
after DWC3 dual-role increased initialization time.  V12 keeps dual-role and
raises `CONFIG_DRIVER_DEFERRED_PROBE_TIMEOUT` from 10 to 60 seconds.

First-boot evidence showed MSM DPU initialization at 18.6 seconds,
`card1-DSI-1` connected, Plasma/KWin running, COM27 and the high-speed UDC
available, Type-C `port0` plus `port0-partner`, and a USB role switch exposing
both host and device roles.  The corrected one-time guard passed
`udc=1 dsi=1 plasma=1`.  The user then confirmed USB was fixed and declined
additional peripheral enumeration testing.  Exact hashes, artifact location
and the acceptance boundary are recorded in
`docs/consolidated-v12-usb-20261130.md`.
