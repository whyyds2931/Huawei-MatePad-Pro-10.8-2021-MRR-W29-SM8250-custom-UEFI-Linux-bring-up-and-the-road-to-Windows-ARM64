# Consolidated v9-v11 status (2026-11-29)

## Current device baseline

The device is currently running `consolidated-v10-usb2-dual-role`, restored
after the v11 trial.  V10 preserves the complete v9 boot/rootfs repair and the
v8 hardware baseline, but its kernel is still gadget-only.

Verified after the rollback:

- kernel `7.2.0-g9814fb2a88ea-dirty`;
- `/dev/loop0` is mounted ext4 read-write and systemd reports `running`;
- COM27 is present and the UDC is `configured`;
- Plasma/KWin and the paired RT8555 backlight are running;
- all four AW88262 amplifiers report `start success`;
- no `super`, `userdata`, `boot`, or patch partition was written.

Current recovery hashes:

```text
81437c5fa64aab184d0985f51378df1a92cfe2c416d9fedce2e7c3610e019cad  recovery-consolidated-v10-usb2-dual-role.img
fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58  recovery_vbmeta-consolidated-v10-usb2-dual-role-unlocked.img
```

The remaining v10 USB limitation is explicit in the runtime log:

```text
CONFIG_USB_DWC3_GADGET=y
# CONFIG_USB_DWC3_DUAL_ROLE is not set
dwc3 a600000.usb: Configuration mismatch. dr_mode forced to gadget
```

## V9 rootfs repair retained by v10 and v11

V9 added a static ARM64 `e2fsck` to the initramfs and changed
`mrr-mount-arch` to repair the nested ext4 image while it is offline, then
verify it before mounting.  A failed repair stops in the diagnostic shell
instead of entering a damaged desktop.  The repair changed the filesystem
state from `clean with errors` to `clean`; no later `EXT4-fs error` was seen.

The v9/v10/v11 ramdisk SHA256 is:

```text
1865fe4bbf1032e5c9359f537cca124cf60d8cc94e4d46cac505d7712f7f3e73
```

Rootfs startup cleanup was also applied and saved in the project:

- obsolete duplicate built-in `.ko` files were moved to
  `/usr/local/lib/mrr-disabled-modules/7.2.0-g9814fb2a88ea-dirty/`;
- `config/systemd/mrr-sensors-start` avoids loading `fastrpc` twice;
- `config/wireplumber/92-mrr-disable-unused-pcm.conf` disables the two PCM
  endpoints with no backend;
- sensors, speaker playback, microphone capture, Wi-Fi and Bluetooth audio
  stayed functional after the cleanup.

## V11 dual-role result: not a stable baseline

V11 was built from v10 by replacing only `Image.gz`.  Its saved pre-build
configuration differs by exactly these four diff lines:

```diff
-CONFIG_USB_DWC3_GADGET=y
-# CONFIG_USB_DWC3_DUAL_ROLE is not set
+# CONFIG_USB_DWC3_GADGET is not set
+CONFIG_USB_DWC3_DUAL_ROLE=y
```

The new kernel kept the same release string and used the following payloads:

```text
60b3b46b86b80c958669093ddccc3126358b27ec2aeb1631cda460311a42c1eb  Image.gz
1865fe4bbf1032e5c9359f537cca124cf60d8cc94e4d46cac505d7712f7f3e73  ramdisk.img
6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1  board.dtb
7d6f34c1c7cfc3b2be562371bbd8dcaed62e150df1ee37dd7af9fecef5462510  recovery-consolidated-v11-usb-dual-kernel.img
```

Runtime evidence proved that the USB change itself worked:

- `/sys/class/typec/port0` and `port0-partner` appeared;
- `/sys/class/usb_role/.../role` reported `device`;
- UDC and COM27 remained available;
- the old `forced to gadget` mismatch disappeared;
- rootfs, backlight and all four SmartPAs still initialized.

However, the physical display was black.  Plasma and KWin were alive, the
connector was `enabled/connected` at `1600x2560@60`, and backlight actual
brightness was 191, but restarting the tty1 Plasma session and reapplying the
mode did not establish a visually verified desktop.  Therefore v11 is a
failed diagnostic candidate, not the current baseline.  The device was
automatically restored to v10 through `reboot bootloader`, followed by flashing
only `recovery_vbmeta` and `recovery`, then `fastboot reboot recovery`.

## Artifacts and evidence

- build script: `scripts/build-consolidated-v11-usb-dual-kernel.py`
- v11 output: `out/arch-flash-consolidated-v11-usb-dual-kernel/`
- v10 rollback verification: `logs/v10-rollback-after-v11.txt`
- v11 black-screen/runtime logs:
  - `logs/v11-black-screen-auth.txt`
  - `logs/v11-black-screen-display.txt`
  - `logs/v11-black-screen-session.txt`
  - `logs/v11-output-state.txt`
  - `logs/v11-desktop-session-restart.txt`
  - `logs/v11-display-modeset-reset.txt`

This investigation is closed by v12.  The dual-role change delayed MSM MDSS
past the 10-second deferred-probe deadline; v12 raised the deadline to 60
seconds, restored the real DSI output, passed the corrected automatic guard,
and was accepted by the user.  See `docs/consolidated-v12-usb-20261130.md`.

