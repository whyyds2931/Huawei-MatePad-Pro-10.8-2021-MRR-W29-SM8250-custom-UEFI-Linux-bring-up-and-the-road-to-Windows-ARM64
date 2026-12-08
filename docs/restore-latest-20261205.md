# MRR-W29 latest Linux restore — 2026-12-05

## Post-restore desktop performance update

The same day, live diagnosis identified expensive Darkly application-widget
painting during window resizing. `KDE/widgetStyle=Breeze` was applied to the
running user configuration and project defaults. The original Dolphin process
improved from about 4.9 to 32 geometry updates/second in the controlled test;
the user confirmed “明显流畅了，拖影基本消失”. See
`resize-lag-fix-20261205.md` for evidence, backup and rollback. The recovery and
archived rootfs images listed below were not rewritten with this later setting.

## Accepted state

The user confirmed that the original Linux desktop is restored and touch is
working. This restore pairs the accepted 2026-11-30 consolidated v12 kernel/DTB
with the actual device root filesystem exported on 2026-12-01. The userdata
mount module is the geometry-locked UUID-independent version tested on the
newly formatted userdata. No further kernel/DTB changes were needed.

## Exact restore sources

- Recovery: `out/fit-rekey-v12-geometry/recovery-v12-geometry-userdata.img`
  SHA256 `c6e6a64fa7c215bb2e8e5caa54e4033fe67dc801188d750f508368cd449ab2ec`.
- Kernel SHA256 `7e9947b9c92031039df613a5fad92e86558bdd76fbcc3d4cba9d395979c22df6`.
- DTB SHA256 `6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1`.
- Compared with accepted v12, initramfs entry contents differ only at
  `etc/arch-image.conf`, `bin/mrr-mount-arch`, and
  `lib/modules/f2fs_mrr_userdata.ko`.
- Root source: `E:/mrr-w29-backup/upload/arch-root.img.zst`.
  Its export manifest identifies `/mnt/ud/mrr-linux/arch-root.img`, exported
  on 2026-12-01. Compressed size: 7,477,252,995 bytes.
  SHA256 `0eff407753d4f5f351a634e693e8a6b7664c2d5efeb24532885e34b55bc69936`.
- Expanded size: 17,179,869,184 bytes; original SHA256
  `44264b95e82ec8dc9a18b1857e236b8bb43c042303ca1dfda6e81cbc99738b50`.
- Device staging replayed the ext4 journal and fixed free block/inode counts;
  subsequent `e2fsck -fn` passed. Pre-publication, post-fsck SHA256:
  `9bdef5623ad38cb0f6649cea504079f40404656f26e707059b573e9d9fee178e`.
  This hash describes the offline image before boot, not the subsequently
  modified running filesystem.

The host copy is at
`E:/mrr-w29-backup/restore-latest-20261205/arch-root-restored.img` and remains
the original expanded export; the filesystem repair was applied to the
separate device candidate.

## Why the earlier recovery stopped at a console

The 2026-11-27 built desktop image (`de3114c1...`) is NOT the device rootfs
used for v12 acceptance. `image-drift-bake-20261127.md` explicitly records
that image as offline-checked but not flashed. It defaults to multi-user,
lacks the device-specific ZAP firmware and several runtime peripheral/USB
services. Its sourced desktop starter exits the login shell when graphical
mode is disabled, causing getty to restart until start-limit-hit.

SDDM being masked is intentional in the accepted system. The supported
desktop path is tty1 autologin -> mrr-start-plasma -> KWin/Plasma. Do not
unmask SDDM as a repair. The actual exported root has graphical.target,
hardware rendering validation evidence and the runtime configuration.

Before the correct rootfs was restored, MDSS sometimes timed out. That alone
did not prove a new v12 kernel defect. The restored system initialized MSM and
rendered correctly without adding a reprobe service or changing timeouts.

## Publication and rollback

The archive was transferred over the restored Wi-Fi connection into a new
userdata file, then verified both compressed and expanded. The candidate was
checked for ext4 identity, desktop target, SDDM mask, ZAP files and required
service links. `mv --exchange --no-copy -T` atomically exchanged the validated
candidate with the current root image; inode identities were verified.

- Active: `/mrr-linux/arch-root.img`, inode 32704.
- Previous temporary system retained:
  `/mrr-linux/arch-root-before-restore-20261205.img`, inode 25091.
- Compressed restore source retained on userdata:
  `/mrr-linux/restore-20261201.img.zst`.
- Reboot used `systemctl reboot --reboot-argument=recovery`.

Never overwrite or fsck the active loop-backed image. A rollback must be
performed with a verified alternate boot path or by a controlled file
exchange followed by an orderly reboot; preserve the running loop backing.

## Runtime evidence

Boot ID: `a6d1b553-4b01-4db3-a7e9-d212b2bb32bd`.

- PID 1 systemd; default graphical.target; system state running; zero failed units.
- Root `/dev/loop0` ext4 rw, backed by restored inode 32704.
- KWin and plasmashell running. KWin reports OpenGL ES, freedreno, FD650,
  OpenGL ES 3.2 Mesa 26.2.7-arch1.1.
- DSI-1 connected/enabled, 1600x2560@60 Hz, scale 2; automatic brightness enabled.
- GT7382 event3; power, volume, gravity and gyroscope input nodes present.
- Touch, radio/audio, peripherals, sensors, display-backlight, speaker route,
  microphone route, USB PHY, OTG, RT8979 and serial-role services active.
  USB fallback oneshot inactive is not a failed unit.
- USB COM30, UDC configured, high-speed. Wi-Fi connected (runtime IP 192.168.1.222).
- Paired RT8555 registered; all four SmartPA devices report start success.
- Battery 99%, charging.
- User confirmed original desktop and touch working.

Logs: `logs/restore-latest-published.txt`, `restore-latest-first-boot.txt`,
`restore-latest-runtime-verified.txt`, `restore-latest-display-gpu-final.txt`.
An initial kscreen diagnostic lacked WAYLAND_DISPLAY and failed; the final
diagnostic used the actual Wayland session and succeeded.

This run did not independently retest audible playback, microphone capture,
external OTG devices, every sensor or HarmonyOS boot. Their existing configs
were restored, and service/driver status is recorded above; do not equate
those checks with new physical acceptance tests.
