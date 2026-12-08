# userdata writer UUID fix (2026-11-27)

The USB NCM recovery environment was healthy (COM29, NCM 426 Mbps, `usb0`),
but `mount -t mrr_f2fs_userdata /dev/sda41` returned `ENODEV`.

Evidence:

- `/dev/sda41`: start `26062848`, sectors `219480064`, F2FS UUID
  `92975890-18a5-4724-917a-ef4ca85f99af`.
- The r8 writer inherited a hard-coded UUID check for the old UUID
  `f9cc368c-cfb2-41df-8948-cd34b2e739da` and deliberately returned `-ENODEV`.
- No userdata formatting or super flash was performed.

The isolated incremental rebuild changes only the 16-byte UUID constant. The
fixed module was loaded temporarily over NCM and mounted userdata read-write;
dmesg reached `Mounted with checkpoint version = 553fe91b`.

The 16 GiB rootfs was streamed to `mrr-linux/arch-root.img`, exactly
`17179869184` bytes. `e2fsck -fy` repaired stale ext4 bitmap/count metadata;
a subsequent read-only fsck completed without errors. The post-repair image
hash is recorded on-device in `/run/arch-root.sha256`.

Artifacts:

- `out/f2fs_mrr_userdata-r8-fix.ko`
- `out/restore-esp/restore-INITRD-uuidfix.img`
- `out/usb-restore-cluster/recovery-usb-restore-cluster.img`

The final maintenance-mode mount test was stopped because it attempted to
reload an already-mounted F2FS container and blocked the recovery shell. The
written image and userdata mount remain intact; do not format userdata.
