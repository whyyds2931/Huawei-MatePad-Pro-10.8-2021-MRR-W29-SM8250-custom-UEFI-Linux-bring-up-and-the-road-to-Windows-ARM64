$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out/storage-v1'
$manifest = Get-Content -Raw -LiteralPath (Join-Path $dir 'manifest.json') | ConvertFrom-Json
$candidate = Join-Path $dir 'recovery-storage-v1.img'
$rollback = Join-Path $root 'out/fit-rekey-v12-geometry/recovery-v12-geometry-userdata.img'
if ((Get-FileHash -LiteralPath $rollback).Hash.ToLowerInvariant() -ne $manifest.base_recovery) { throw 'Rollback mismatch' }
if ((Get-FileHash -LiteralPath $candidate).Hash.ToLowerInvariant() -ne $manifest.recovery) { throw 'Candidate mismatch' }
if ($manifest.kernel -ne '7e9947b9c92031039df613a5fad92e86558bdd76fbcc3d4cba9d395979c22df6') { throw 'Kernel changed' }
if ($manifest.dtb -ne '6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1') { throw 'DTB changed' }
if (!(Get-Content -LiteralPath (Join-Path $dir 'qemu-result.txt') | Where-Object { $_ -eq $manifest.recovery })) { throw 'Candidate has no matching QEMU validation' }
if (!((& $fb devices) -match "^$serial\s")) { throw 'Tablet is not in fastboot' }
& $fb -s $serial flash recovery $candidate
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
