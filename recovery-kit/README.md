# MRR-W29 Linux / HarmonyOS recovery kit

Prepared: 2026-12-05 (Asia/Shanghai)

中文执行说明见 `恢复方案.md`。

This kit retires the iPadOS preload experiment and restores the existing,
already validated dual-boot layout:

| Path | Owner | Rule |
| --- | --- | --- |
| `boot` | stock Huawei HarmonyOS / ABL | restore only from the matching stock package |
| `recovery` + `recovery_vbmeta` | MRR Linux U-Boot + FIT | always flash as a verified pair |
| `userdata` | Huawei F2FS | never format; Harmony data and `mrr-linux/arch-root.img` coexist |
| `preload` | stock Huawei preload | restore from the matching stock package; iPadOS used this partition |
| `super` | stock HarmonyOS dynamic partitions | preserve unless a readback proves it differs from the stock baseline |
| `misc` | Android BCB | never overwrite wholesale; only a bounded BCB command update is allowed |

The current host-side Linux release pair is:

- `H:\matepad-linux\out\arch-flash-consolidated-v12-usb-dual-probe60\recovery-consolidated-v12-usb-dual-probe60.img`
  SHA-256 `f178361099ab187321f8678554ca29507a440f9805fcdfa31763318a81518f64`.
- `H:\matepad-linux\out\arch-flash-consolidated-v12-usb-dual-probe60\recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img`
  SHA-256 `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`.

The historical 2026-11-26 recovery backup was migrated to
`E:\mrr-w29-backup\recovery-baseline-20261126`. Its migration manifest contains
a SHA-256 for every file. The stock 3.0.0.300 package is staged separately by
`prepare-stock-baseline.ps1`.

## Recovery order

1. For this new tablet, skip a fresh device backup as requested. The historical
   verified recovery baseline remains available on E: as a project rollback.
2. Restore stock HarmonyOS `boot` and `preload` from the staged stock baseline.
   Preserve `super` unless its readback differs or HarmonyOS still cannot boot.
3. Flash the Linux `recovery_vbmeta` and `recovery` pair. This leaves stock
   HarmonyOS boot and userdata untouched.
4. If the Linux root image needs repair or new drivers, edit a copy offline
   with `inject-modules.sh`, verify it, then replace only
   `userdata/mrr-linux/arch-root.img` through the recovery environment.

## Module injection model

`inject-modules.sh` takes an ext4 root image, makes a new output image, mounts
the output through a loop device, installs `.ko` files under
`/usr/lib/modules/<release>/extra/mrr-injected`, runs `depmod`, writes an
in-image manifest, unmounts, then runs `e2fsck` and SHA-256 verification.

The kernel release must match the module vermagic and the booted Linux kernel.
The known MRR root lineage uses `7.2.0-g9814fb2a88ea-dirty`; the script checks
each module with `modinfo` and refuses a mismatched release unless the caller
explicitly supplies the correct release.

The recovery FIT/initramfs is different: it is hash-covered and cannot be
treated as a mountable module image. Initramfs changes must use the existing
FIT repack pipeline and produce a new recovery/recovery_vbmeta pair.

## Files

- `prepare-stock-baseline.ps1`: copy the stock restore inputs to E: and hash them.
- `backup-live-linux.py`: optional future backup tool; it is not part of this
  new-tablet deployment.
- `verify-backup.py`: independently re-read compressed streams and compare
  compressed/raw sizes and SHA-256 values with the backup manifest.
- `materialize-root-image.py`: reconstruct an ext4 image from either a current
  single gzip or the historical contiguous `seg00.gz`… backup set.
- `inject-modules.sh`: safe offline ext4 image module injection.
- `preflight-dualboot.ps1`: validate host files and device identity; read-only.
- `flash-linux-recovery.ps1`: explicitly gated write of only recovery and
  recovery_vbmeta.
- `restore-harmony-core.ps1`: explicitly gated restore of stock boot and
  preload; it does not touch userdata, recovery, super, GPT, misc, or NV.

## Hard stops

- Never flash `userdata`, GPT, `oeminfo`, `persist`, modem NV, or `misc` as part
  of routine dual-boot recovery.
- Never mix a recovery image with a vbmeta from another build.
- Never inject modules into the sole copy of `arch-root.img`.
- Never restore the file named `restore-boot.img.BROKEN-DO-NOT-FLASH`.

