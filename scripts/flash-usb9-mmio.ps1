$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $env:USERPROFILE 'matepad-usb9/mic4-usb9-mmio'
$rollback = Join-Path $env:USERPROFILE 'matepad-usb7/mic4-usb7-charge2/recovery-mic4-usb7-charge2.img'
if ((Get-FileHash -LiteralPath $rollback).Hash.ToLowerInvariant() -ne 'a81eb7b2fda2aca516717d8f3e3f4a1c80364515412b65a0663fc0907d7d158a') { throw 'Rollback mismatch' }
$manifest = Get-Content -LiteralPath (Join-Path $dir 'SHA256SUMS')
$files = @('recovery-mic4-usb9-mmio.img','recovery_vbmeta-mic4-usb9-mmio-unlocked.img')
foreach ($file in $files) {
    $line = @($manifest | Where-Object { $_ -match ('^[a-f0-9]{64}  ' + [regex]::Escape($file) + '$') })
    if ($line.Count -ne 1) { throw 'Missing checksum' }
    if ((Get-FileHash -LiteralPath (Join-Path $dir $file)).Hash.ToLowerInvariant() -ne $line[0].Substring(0,64)) { throw 'Candidate mismatch' }
}
if (!((& $fb devices) -match "^$serial\s")) { throw 'Tablet is not in fastboot' }
& $fb -s $serial flash recovery (Join-Path $dir $files[0])
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta (Join-Path $dir $files[1])
if ($LASTEXITCODE -ne 0) { throw 'Vbmeta flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
