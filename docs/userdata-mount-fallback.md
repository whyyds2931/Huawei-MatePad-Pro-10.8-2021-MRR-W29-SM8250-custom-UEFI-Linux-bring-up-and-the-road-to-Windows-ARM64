# Userdata mount fallback (v37)

The MRR-W29 userdata partition is `/dev/sda41` (F2FS UUID
`f9cc368c-cfb2-41df-8948-cd34b2e739da`).  The Huawei-compatible read-only
module can read it, but the current writable module returns `-117` while
initialising the segment manager.  This is a filesystem compatibility failure,
not evidence that the partition should be formatted.

The v37 candidate contains:

- `f2fs_mrr_userdata.ko` r4, which logs checkpoint flags, journal counts and
  the first failing segment-manager phase;
- `f2fs_mrr_ro.ko` r3, used only as the safe fallback;
- the in-kernel `overlay.ko` module;
- a desktop mount helper that tries writable userdata first, then remounts
  userdata read-only and mounts `desktop.img` read-only under a tmpfs overlay.

In fallback mode, Linux changes are temporary and are discarded at shutdown;
the real userdata partition and HarmonyOS files remain read-only.  The normal
writable path is unchanged when it succeeds.  No formatter, `fsck -y`, discard,
or partition write is used by this candidate.

Offline payload checks passed.  The candidate still requires a controlled
Fastboot test before it is considered hardware-validated.

## Hardware validation (2026-11-12)

The v37 candidate was flashed to the identified tablet (`UDT6R21714000933`);
Fastboot returned `OKAY` for both `patch` and `boot`.  No userdata command was
issued.  The writable module still reports `build_curseg failed: -117`, after
which the fallback succeeds:

```text
/dev/sda41 on /run/android-data-rw type mrr_f2fs_ro (ro,...)
/dev/loop0 on /run/mrr-desktop-lower type ext4 (ro,...)
mrr-desktop-tmp on /run/mrr-desktop-tmp type tmpfs (rw,...)
overlay on /run/mrr-desktop-image type overlay (rw,...)
DESKTOP_STARTED
```

Xorg, `xfce4-session`, and `xfwm4` were running.  A file written through the
desktop root returned `OVERLAY_WRITE_OK`, while the corresponding path under
`/run/android-data-rw` remained absent (`USERDATA_UNCHANGED`).  Thus the tablet
now has a working Linux desktop without requiring a writable userdata mount;
changes made in this fallback mode are RAM-only and disappear on reboot.
