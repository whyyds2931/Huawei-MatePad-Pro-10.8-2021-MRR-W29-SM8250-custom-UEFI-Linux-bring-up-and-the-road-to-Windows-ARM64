# MRR-W29 no-return menu and desktop fix

The no-return image now keeps `AutoReturnDxe` absent.  The SimpleInit menu has
two real entries:

- **Linux Desktop** loads the EFI-stub kernel and persistent initramfs.
- **HarmonyOS (Huawei ABL)** starts `MrrHarmonyApp` only after the user selects
  it.  The application finds the patch ESP, checks the 96 MiB `stockboot.img`
  Android header and size, copies it block-by-block to the GPT `boot`
  partition, verifies each write, and resets.  Huawei ABL then performs the
  normal HarmonyOS handoff.  It is not a ReadyToBoot or timer callback.

SimpleInit's `abootimg = @esp:/stockboot.img` path is intentionally not used:
on MRR-W29 it jumps into the HarmonyOS kernel without Huawei ABL and produces
the known `SimpleInitMain.dll` synchronous/recursive exception.

The initramfs no longer assumes `/dev/sda41`.  It identifies userdata by the
measured GPT start/size and UUID, waits for UFS enumeration, and records
failures in `/run/desktop-start-failure.txt` and `/run/desktop-start.log`.
The UUID parser accepts the BusyBox `blkid /dev/sda41: UUID="..."` output used
by this kernel.
The existing writable-F2FS-first, read-only-overlay fallback is unchanged.

`scripts/flash-no-return-linux.ps1` also restores the saved, known-good
`recovery-current.img` and `recovery_vbmeta-current.img` before flashing boot,
patch, and synchronized `reserved1`.
If recovery must be repaired separately, the same hash-checked operation is
available as `scripts/restore-readback-recovery.ps1 -ConfirmFlash`.
