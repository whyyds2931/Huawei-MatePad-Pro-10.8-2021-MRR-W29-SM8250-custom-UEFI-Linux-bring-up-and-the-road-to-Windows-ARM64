$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out/storage-v1-quiet'
$manifest = Get-Content -Raw -LiteralPath (Join-Path $dir 'manifest.json') | ConvertFrom-Json
$candidate = Join-Path $dir 'recovery-storage-v1.img'
$rollback = Join-Path $root 'out/storage-v1/recovery-storage-v1.img'
if ((Get-FileHash -LiteralPath $rollback).Hash.ToLowerInvariant() -ne 'f36c18896fb4bbbb11f7fc831606aa016ebb76968d5180b809ffe9262254036f') { throw 'Known-good rollback mismatch' }
if ((Get-FileHash -LiteralPath $candidate).Hash.ToLowerInvariant() -ne $manifest.recovery) { throw 'Candidate mismatch' }
if ($manifest.dtb -ne '6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1') { throw 'DTB changed' }
if (!(Get-Content -LiteralPath (Join-Path $dir 'qemu-result.txt') | Where-Object { $_ -eq $manifest.recovery })) { throw 'Candidate has no matching QEMU validation' }
if (!((& $fb devices) -match "^$serial\s")) { throw 'Tablet is not in fastboot' }
& $fb -s $serial flash recovery $candidate
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
