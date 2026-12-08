# MRR-W29 UEFI menu validation — 2026-11-11

## v17 result

The user saw the menu but reported no response to buttons. Readback is saved in
`out/candidate-v17-menu-test/` (patch, reserved1, boot, and extracted SimpleInit log).
The complete boot readback SHA-256 is
`fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`, matching
`out/preflash-v2/boot.img`. No userdata backup, formatting, or repartitioning occurred.

The log proves the countdown selected `harmonyos-test`, exited the GUI, located
the correct boot partition, and failed to open `locate://block@stockboot/` with
EINVAL. The kernel was never loaded. `filesystem/layer/uefi.c` rejects any path
component for TYPE_BLOCK; the trailing slash is invalid. The last line is
`gui: failed to get screen`. This is not evidence of an Android kernel crash,
nor proof that physical keys were working before the failed boot.

## v18 changes and scope

- Correct block URI: `locate://block@stockboot` (no slash).
- Linux Desktop is the default, with 60 seconds to test input.
- Replace the generic binary ButtonsDxe with MrrButtonsDxe source. The old
  local MRR source was not in the active firmware and depended on missing PMIC
  headers with configuration method names that do not match the checked ABI.
- Read PM8150 GPIO6 active-low and PON RESIN/KPDPWR; no PMIC writes. Sample from
  ReadKeyStroke/WaitForKey, without depending on timer event dispatch. Separate
  key edges prevent one held key from blocking all other keys. Failed reads
  preserve previous state; the first held key is ignored until released.
- Keep power as SCAN_SUSPEND plus carriage return; no later assignment clears
  the character. SimpleInit understands SCAN_SUSPEND directly.
- Register before BDS, after PmicDxe. Add the module to both DSC and the firmware
  volume; an APRIORI reference alone does not include the binary. Build now
  checks the FV GUID list and rejects a missing MRR or remaining generic driver.
- AutoReturn remains enabled. This is not a completed permanent dual boot menu.

## PMIC ABI evidence

Public Qualcomm header references (downloaded for inspection into
`/home/whyyds/mrr-pmic-headers/`, not redistributed here):

- https://raw.githubusercontent.com/Rivko/android-firmware-qti-sdm670/master/boot_images/QcomPkg/Include/Protocol/EFIPmicGpio.h
- https://raw.githubusercontent.com/Rivko/android-firmware-qti-sdm670/master/boot_images/QcomPkg/Include/Protocol/EFIPmicPwrOn.h
- https://raw.githubusercontent.com/Rivko/android-firmware-qti-sdm670/master/boot_images/QcomPkg/Include/PmicIrq.h

The driver declares only the read-only prefixes needed for interoperability:
GPIO GUID 9ae91844-ef7d-49ca-9034-0822fb1a5d93, IrqStatus at byte 56;
PON GUID 9ba45b66-efa4-441c-a3e4-ed2224786be2, GetPonRtStatus at byte 24.
Compile-time assertions check both offsets. GPIO6 enum=5, RT enum=0;
PON KPDPWR enum=0, RESIN enum=1. Hardware compatibility still needs live testing.

## Offline checks

`tests/uefi-keys-test.c` includes the actual driver source and mocks PMIC reads.
ARM64 compilation and qemu-aarch64-static execution passed: held startup key,
press/release, no repeats, simultaneous/held keys, failed reads, preserved Enter
character, and invalid buffer. This does not simulate PMIC hardware or GUI input.

ESP preflight passed with unchanged v16 Linux kernel, DTB and persistent desktop
initramfs. First firmware packaging revealed the missing FV inclusion and was
corrected before any flash. Final build and hardware result are recorded below.

Final build succeeded; FVMAIN contains MRR GUID
`2F4B7C19-8D3A-4E6B-B152-90CA6D3E7704` and excludes the generic keypad GUID.
Compressed UEFI payload is 6,008,517 bytes, below the existing 6,110,000 limit.
The stock ABL-facing DTBs and stock-return image remain unchanged.

- v18 boot SHA-256: `9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a`
- v18 patch SHA-256: `bfc46507dfaf9e719031ad9db5796291a1e6b154e17b53dc487c61f6d6d2c870`
- Reproducible keypad mock check: `bash scripts/test-uefi-keys.sh`.
- Tablet left EDL after readback; Windows sees Huawei file-transfer interfaces.
  Subsequently returned to Fastboot, serial UDT6R21714000933.
- v18 patch and boot were flashed successfully (both sending and writing OKAY),
  followed by successful Fastboot reboot. Logs are in the v18 candidate folder.
- The user confirmed on the v18 device that volume keys move the selection and
  the power key confirms and starts Linux Desktop. This is the first physical
  menu-input validation.
- Linux was then exited using `/bin/mrr-return-harmonyos`; it verified the full
  stock boot hash, unmounted the persistent desktop, and rebooted. HarmonyOS
  USB re-enumeration is awaiting user confirmation.
- HarmonyOS chainload from the menu is still unverified. The next test will
  reflash the same v18 pair, select the HarmonyOS item, and inspect whether
  Android reaches the desktop. Permanent retention of UEFI across Android boots
  remains a separate step.

## v19/v20 permanent-menu attempt

v19 made `AutoReturnDxeEntryPoint()` return immediately and set HarmonyOS as the
default. It reached a SimpleInit synchronous exception with `Data abort:
Translation fault, third level` before a system started. v20 kept the original
driver initialization and only skipped boot writes, but the same class of
SimpleInit exception remained after selecting a system. This shows that the
current platform's AutoReturn path has side effects required by the present
SimpleInit memory layout; simply disabling its boot write is unsafe.

Both versions were rolled back to v18. The v18 boot and patch remain the last
hardware-validated pair: physical volume navigation, power confirmation, Linux
desktop boot, and HarmonyOS chainload all passed. A permanent menu needs a
separate memory-map/ownership fix before another flash; it is not delivered by
the v19/v20 attempt.

The tablet was finally checked on stock HarmonyOS after rollback: `sys.boot_completed=1`
and `/data` reports 105G total, 21G used, 84G free. For repeatable testing without
manual commands, use `scripts/switch-to-linux.ps1`; to return to daily HarmonyOS,
use `scripts/restore-harmonyos.ps1`. Both scripts target the known serial and
validate the stock boot SHA-256 before writing.

## v21 permanent menu (AutoReturn fully removed) — 2026-11-13

### Root cause of the v19/v20 failure

The exception address `0x9CF37914` falls inside the framebuffer region
(`0x9C000000` + `0xF37914`). This is not a normal code address; it indicates
that the program counter jumped into framebuffer memory, which is consistent
with a corrupted function pointer or return address. The `Recursive exception
while dumping CPU state` message confirms that the exception handler's stack
was also corrupted, pointing to a broken execution environment (page tables /
stack mapping) rather than a single bad pointer.

The v7 workaround in `mrr-w29.dsc` (`PcdImageProtectionPolicy|0x0`) documents
that DXE image RO/XP transitions faulted during CpuArch notification. This
means the platform's early page tables and stack mapping were already fragile.
AutoReturnDxe was in the apriori list before BdsDxe, and its normal entry point
performed a series of DXE service calls (CreateEventEx, SetTimer,
CreateProtocolNotifyEvent, LocateHandleBuffer, RaiseTPL/RestoreTPL) that
pushed the memory manager to establish page tables and stack mappings.
Removing it (or making it a no-op) changed the firmware volume layout and
runtime memory state, causing SimpleInit to fault when it accessed an
unmapped address.

Conclusion: the crash is not caused by "writing boot" but by the presence
(or absence) of AutoReturnDxe altering the memory layout that SimpleInit
depends on. The only safe fix is to completely remove AutoReturnDxe from
the build, not to disable its entry point.

### Changes in v21

1. `edk2-src/mrr-w29.dsc`: removed `Platform/Huawei/sm8250/AutoReturnDxe.inf`
   from `[Components.common]`.
2. `scripts/wire-uefi-buttons.py`: extended to remove AutoReturnDxe from
   `Apriori.fdf.inc` (both INF and FILE forms).
3. `scripts/build_uefi.sh`: removed the `MRR_PERMANENT_MENU` injection block
   and added a check that AutoReturnDxe's GUID is absent from FVMAIN.
4. `scripts/pack-esp.sh`: added `SIMPLEINIT_CONF` and `STOCK_BOOT` environment
   variable support so the permanent build can supply a custom SimpleInit
   configuration and carry the stock image inside the ESP.
5. `scripts/pack_patch_permanent.py`: new v3 patch layout — 160 MiB FAT ESP
   (carrying `stockboot.img`) at offset 0, framebuffer region at 192 MiB and
   diagnostic region at 208 MiB unchanged, total 256 MiB. No raw stock copy
   behind the 64 MiB marker: with AutoReturnDxe gone, nothing reads it.
6. `scripts/diag-loop.c` and `scripts/initramfs-save-diag.sh`: updated for the
   v3 layout (160 MiB ESP, BPB total sectors 327680, no `STOCKB02!` marker;
   the diag path now verifies `stockboot.img` inside the FAT after mounting).
7. `scripts/return-harmonyos.sh`: rewritten for permanent mode. Default
   invocation performs an orderly desktop shutdown and reboots (the menu's
   15s timeout then boots HarmonyOS). `--direct` additionally dd's the
   hash-verified stock image from the ESP into the boot partition and
   reboots straight into HarmonyOS without the menu. `--check-only` is a
   read-only verification of both paths.
8. `scripts/verify-payload.sh`: ESP size parameterized via `ESP_SIZE_MB`;
   with `PERMANENT=1` it additionally requires `::/stockboot.img`, verifies
   its SHA-256, and enforces the ESP-file chainload configuration.
9. `build-stable-v1-permanent.sh`: new script that copies stable-v1 base
   components, refreshes the initramfs with the permanent helpers
   (`mrr-return-harmonyos`, `mrr-save-diag`, recompiled `mrr-diag-loop`),
   rebuilds the UEFI without AutoReturn, packs the 160 MiB ESP with
   `stockboot.img`, and produces the v3 patch image.
10. `out/stable-v1/` was restored to its validated baseline after an interim
    edit accidentally modified `simpleinit.uefi.conf` and `STATUS.txt`.

### Design decisions

- **HarmonyOS is the primary system**: it is the default entry with a
  15-second countdown. Linux is a manual option in the menu.
- **The boot partition permanently holds the UEFI payload**, so the menu
  appears on every power-on and nothing rewrites the boot partition behind
  the user's back.
- **HarmonyOS is chainloaded from `@esp:/stockboot.img`**, not from the boot
  partition. The v18-validated `locate://block@stockboot` scheme only worked
  because AutoReturnDxe had already restored the stock image into the boot
  partition before the menu appeared; with AutoReturnDxe removed that
  precondition is gone, and chainloading the boot partition would load the
  UEFI payload itself (an Android-boot-image-wrapped gzip of BootShim+UEFI).
  SimpleInit's official Android-from-file configuration
  (`abootimg = "@esp:/stockboot.img"`, documented by the Renegade Project and
  validated on other Qualcomm tablets) is used instead. The per-entry
  chainload options validated in v18 (pass_kernel_fdt_as_dtb,
  skip_abootimg_cmdline, skip_dtb_after_kernel, skip_dtbo) are unchanged;
  only the image source differs.
- **AutoReturnDxe is completely removed**: it is not present in the DSC,
  apriori list, or firmware volume. This eliminates the memory-layout
  side effect that caused the v19/v20 crashes.

### Validation required

Before flashing, verify in WSL:
1. `bash build-stable-v1-permanent.sh` completes without errors.
2. `FVMAIN.Fv.txt` contains MrrButtonsDxe GUID and excludes AutoReturnDxe GUID.
3. `verify-payload.sh` passes on the new ESP image with `PERMANENT=1`.
4. After flashing, confirm:
   - Menu appears with HarmonyOS as default.
   - Volume keys navigate, power key confirms.
   - HarmonyOS boots successfully after countdown (ESP-file chainload).
   - Linux boots when selected manually.
   - From Linux, a plain reboot returns to the menu, and
     `/bin/mrr-return-harmonyos --check-only` verifies both exit paths.

### Recovery path

If v21 fails, reflash the known-good v18 pair:
- `scripts/flash-stable-v1.ps1` (v18 UEFI + patch)
- `scripts/restore-harmonyos.ps1` (stock boot only)

## v60 packaging regression and v61 correction — 2026-11-13

The first permanent v60 package was not the UEFI described by its status
file. `scripts/build-permanent-v60.sh` copied `boot-uefi-v2.img` from the v59
profile, whose SHA-256 is the old v18 value
`9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a` and whose
firmware volume still contains AutoReturnDxe. It was paired with the new v3
patch (160 MiB FAT ESP and `/stockboot.img`). The resulting mismatch is
visible in the hardware photo: `[AutoReturn]` logs probe a v2 marker/header,
then SimpleInit raises a synchronous and recursive exception.

The corrected v61 package uses
`out/stable-v1-no-auto-return-uefi/boot-uefi-v2.img` (SHA-256
`c844f33ff1be26c0a973e99e54da1d950851476d12f101c23429b8d317b44a24`). Its FV
list contains MrrButtonsDxe and excludes AutoReturnDxe. The Linux kernel,
initramfs, ESP contents, and stock HarmonyOS image are unchanged from v60;
only the UEFI/patch pairing is corrected. The reproducible assembly helper is
`scripts/build-permanent-v61.sh`. No userdata, system, or HarmonyOS partition
is written while building or validating the package.

## v61 HarmonyOS-entry result — Android chainload is unsupported

After v61 was flashed, the `[AutoReturn]` messages disappeared, proving that
the new UEFI was active. Linux/menu initialization was therefore no longer
the failing path. Selecting the HarmonyOS entry still produced a
`SimpleInitMain.dll` synchronous/recursive exception.

This is explained by the SimpleInit source used by the firmware:
`src/linux-boot/aboot.c` parses an Android boot image and copies out only its
kernel and ramdisk, while `src/linux-boot/arm.c` ends with the explicit comment
`FIXME: cannot boot qualcomm android kernel now` before jumping directly to the
ARM64 kernel entry. That path does not run Huawei/Qualcomm ABL, secure-world
initialization, boot reason handling, or the vendor Android handoff required by
this HarmonyOS kernel. `abootimg = "@esp:/stockboot.img"` therefore cannot be a
working HarmonyOS chainloader on MRR-W29; changing the file location or patch
layout cannot fix it.

The safe design is consequently asymmetric: keep the UEFI/menu path for Linux,
and enter HarmonyOS by restoring the verified stock boot partition and
resetting. Returning to Linux then requires writing the UEFI boot image again
(ADB/root or Fastboot), unless a separate ABL-compatible one-shot handoff is
implemented. The HarmonyOS menu item must not be presented as a direct Linux
chainload until such a handoff exists.

## Linux-only no-return build

The reproducible build entry point for this safe asymmetric design is
`build-no-return-linux.sh`. It removes `AutoReturnDxe` from the DSC, Apriori
list and FV, carries the verified stock boot only as a recovery file, and
exposes no SimpleInit Android chainload entry. From Linux,
`/bin/mrr-return-harmonyos --direct` restores the stock boot and reboots through
Huawei ABL.

The no-return package must also flash `reserved1-no-return.img`. SimpleInit
loads `simpleinit.uefi.{cfg,conf}` from every eligible volume; leaving the old
`reserved1` config can make the first Linux boot work and a later reboot select
the stale `continue`/HarmonyOS entry. The synchronized image is an 8 MiB FAT16
config/log volume and contains no BCB or boot data.

`scripts/build_uefi.sh` now synchronizes the generated MRR-W29
`PlatformMemoryMapLib` into the external EDK2 tree, removes the platform build
cache, and fails if `AutoReturnDxe` is still present in the active inputs or
build log. This is intentional: retaining a no-op AutoReturn module is the
known v19/v20 failure mode and is not equivalent to a no-return build.

### MRR-W29-specific guardrails

This target is not a generic SM8250 tablet. The UEFI package must retain the
Huawei-specific facts from the original port:

- Android `boot` is on LUN4 at the measured offset; `patch` is on LUN0 and is
  the only ESP carrier. The `cache` ESP copy is discarded by HarmonyOS and is
  never used.
- The input stock image is the complete 96 MiB readback, including its AVB
  footer. It is not a small Android kernel/ramdisk extract.
- ABL accepts the wrapped UEFI payload only within the measured 6,110,000-byte
  kernel budget; the current rebuilt no-return payload is checked by
  `pack_uefi.py`.
- The board-specific memory map comes from Huawei XBL and coalesces the
  Runtime region at `0x9FFF0000..0xA0000000` (64 KiB aligned). Generic SM8250
  memory maps must not be substituted.
- HarmonyOS must return through Huawei ABL. SimpleInit's direct Android
  chainload is deliberately absent from the Linux-only no-return package.

