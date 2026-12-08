# Current latest runtime record — 2026-11-25

> Latest 2026-11-27 (image rebuild): the desktop rootfs and ext4 image were
> rebuilt from the repository for the first time since 11-20, after baking the
> device-only tuning into it (backlight udev/permissions, interrupt touch
> driver under the boot kernel release, Darkly/Papirus/Ant-Dark theming, panel
> layout, wallpaper).  Three real build defects fell out: uid 1001 can never be
> chowned inside the build namespace (now fixed by `mrr-ownership.service` at
> boot), out-of-tree modules were installed under a release the boot kernel
> never consults (now derived from vermagic), and `darkly` is an AUR package
> (now shipped as a local repack).  Artifacts: `arch-desktop-root.img.gz`
> 2,563,647,077 B, image SHA256 `de3114c1…`, 82/82 offline assertions pass.
> Not flashed yet.  See [image drift bake](image-drift-bake-20261127.md).

> Latest 2026-11-26 (power/suspend): the image was shipping with
> `sleep.target`/`suspend.target` **static**, not masked, and `CanSuspend=yes`
> — the `systemctl mask` in the build ran inside a chroot, failed to reach
> PID 1, and its error was swallowed by `|| true`. Plasma 6 also reads
> `powerdevilrc`, not the `powermanagementprofilesrc` the build installed, so a
> fresh image would auto-suspend after 10 min and take the USB serial down.
> Fixed with `config/desktop/powerdevilrc-mrr`, `systemctl --root=/ mask` plus
> link assertions, and new offline checks. Device now reports `CanSuspend=no`
> with all five sleep targets masked. See
> [power/suspend serial fix](power-suspend-serial-fix-20261126.md).

> Latest 2026-11-26 (video decode): **no hardware decode yet.** The DT venus
> node is `okay`, but SM8250 must bind through the **iris** driver — venus's
> `qcom,sm8250-venus` match is compiled out whenever
> `CONFIG_VIDEO_QCOM_IRIS=m`. The mc/v4l2/videobuf2/iris modules were built and
> pushed over WiFi; iris probe first failed on a vendor-DT `interconnects`
> specifier the ICC core cannot resolve (`error finding src node`), bypassed by
> a temporary module patch (bandwidth votes stay disabled until the DT is
> fixed). Then the TZ Secure PIL rejected the generic linux-firmware venus-5.2
> image: `pas_init_image(PAS 9)` returns `-EINVAL`; the device needs the
> Huawei-signed venus firmware pulled from `super`/vendor. Software decode:
> 720p H.264 ≈ 30.2x realtime. Modules are not auto-loaded; a reboot restores
> the prior state. See [video decode probe](video-decode-probe-20261126.md).

> Latest 2026-11-26 (lock screen): lock/unlock regressed on the no-SDDM desktop.
> `Lock` via `org.freedesktop.ScreenSaver` and `loginctl lock-session` both lock;
> `loginctl unlock-session` unlocks without restarting KWin. The device config
> had drifted to `Autolock=true Timeout=2` while the repo template keeps
> `Autolock=false`; it was restored and re-verified after a cold boot (195 s idle
> stays unlocked). Password authentication and the lock-screen OSK remain
> unverified. See [lock screen regression](lockscreen-regression-20261126.md).

> Latest 2026-11-26 (session/VT): the image no longer runs a display manager.
> `getty@tty1` autologins `mrr` and `mrr-start-plasma` starts Plasma; SDDM is
> masked because its `SeatManager` can create a second seat on every
> `CanGraphical` rising edge and start a greeter on the VT the live session
> owns, which demoted the session and broke KWin. Cold boot verified with zero
> `Atomic commit failed` lines. See
> [SDDM/VT conflict fix](sddm-vt-conflict-fix-20261126.md).

> Audio follow-up: playback stalled later in the SMP2P13 session. Audio services
> were recovered and playback timer scheduling enabled; user confirmed both test
> tones and applications audible. Long-term prevention remains unverified. See
> [audio recovery evidence](audio-timer-recovery-20261126.md).

> Latest 2026-11-26: now running **mic4-smp2p13 (#31) + OTG12 rootfs modules**.
> Both flashed partitions passed SHA256 readback. SLPI duplicate IRQ fix,
> desktop audio routing/volume and two DPMS cycles passed runtime checks.
> See [current flash record](smp2p13-flash-20261126.md).
> The mic4-otg10 record below is retained as the verified rollback baseline.

> 2026-11-26 update: the flashed image remains mic4-otg10. OTG12 external
> module/rootfs corrections are installed and verified after a clean recovery
> boot. Physical mouse works; the flash disk passes a 512 MiB read on hub port 4,
> while port 2 fails enumeration. A test-induced Type-C unbind bug remains
> documented; do not unbind the Type-C driver while sourcing. See
> [OTG12 evidence and recovery state](otg12-runtime-20261126.md).

## Flashed version

The tablet is currently running **`mic4-otg10`**:

- Package: `C:\Users\聆语\matepad-otg10\mic4-otg10`
- Recovery SHA256: `18720166219a0145540aac3c5ee995e8fa475a026df00e6e32adf53cbffdc217`
- Recovery vbmeta SHA256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- DTB SHA256: `f55d3d846f4b379c18f730c488f5e4fdf94b435cbf83dbe617d740861dace7e4`
- Kernel SHA256: `358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc`
- Initramfs SHA256: `5a769c71dfd8e3ac68172ad0ef6fe631eaffcf59dcde801e9cd61eee6a05847`
- Kernel remains the previously verified mic4 kernel; OTG10 changes the DT and loads an external module.

Flash script: `scripts/flash-otg10.ps1`. It validates the package and USB7 rollback image, then uses `fastboot reboot recovery`.

## Runtime additions

The following are installed on the Arch rootfs:

- `mrr-otg10.service` — loads the protected external RT6160 OTG VBUS module; now `Type=oneshot`, `RemainAfterExit=yes`, and active (exited).
- `mrr-rt8979-detector.service` — reads RT8979 I2C15/0x25 status and applies conservative input current limits.
- `/var/lib/mrr-otg10/mrr-otg-vbus.ko` — external OTG regulator module, output gate kept off until source mode.
- `/usr/local/sbin/mrr-rt8979-detector` — detector daemon.

Current runtime check:

- `mrr-otg10`, `mrr-rt8979-detector`, `mrr-charger`: active
- Failed systemd units: none
- USB role: `device`
- UDC: `configured`
- GPIO91: low, GPIO100: low, GPIO114: high, GPIO162: low
- Charger: `Charging`, input limit `500000 uA` on the present PC/Hub connection

## Verified behavior

- Type-C role transition `device -> host -> device` succeeded without reboot.
- xHCI host test exposed 480M and 10000M root-hub capability.
- UDC returned to `configured` after restoring device mode.
- OTG VBUS output remained off during the controller-only test.
- Existing audio, microphone, display brightness, suspend/resume and serial behavior remain available from the prior USB9 validation.

Physical OTG keyboard/mouse, VBUS load, and over-current shutdown still require an actual OTG adapter and peripherals.

## Charging icon diagnosis

The kernel reports the charger online and charging, but the current PC/Hub path is detected by RT8979 as **SDP** (`status2=0x20`). The detector therefore limits input to 500mA. Battery net current is slightly negative, so UPower correctly reports the battery as `discharging`; the desktop charging icon is therefore absent. This is expected on the current PC/Hub path and does not mean the charger node is offline.

UPower objects:

- `pm8150b-charger`: `Charging`, `online=yes`
- `qcom-battery`: charger status is `Charging`, but net current is about `-29mA`
- UPower battery state: `discharging`
- UPower line-power object: `online=yes`

A wall charger or fast charger is required to validate DCP/CDP/FCP/SCP behavior. The current runtime only applies SDP 500mA and DCP/CDP up to 1.5A. Huawei FCP/SCP or USB-PD 9V negotiation is **not yet implemented**.

## Rollback and prior references

- Immediate rollback: `scripts/flash-usb7-charge.ps1`
- USB7 recovery SHA256: `a81eb7b2fda2aca516717d8f3e3f4a1c80364515412b65a0663fc0907d7d158a`
- Earlier USB3 MMIO investigation: `docs/usb9-usb3-mmio-and-board-id-20261125.md`
- OTG/fast-charge implementation notes: `docs/otg-fastcharge-progress-20261125.md`

This record intentionally distinguishes controller tests from physical accessory tests and does not claim that fast charging or HID has been fully signed off.
