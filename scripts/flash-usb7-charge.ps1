$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $env:USERPROFILE 'matepad-usb7/mic4-usb7-charge2'
$rollback = Join-Path $env:USERPROFILE 'matepad-mic4/recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img'
if ((Get-FileHash -LiteralPath $rollback).Hash.ToLowerInvariant() -ne '0b92bd0755d08334e36a9f3faec8168aaf0524e7f6a1286a34fb5a3bb86592ec') { throw 'Rollback mismatch' }
$manifest = Get-Content -LiteralPath (Join-Path $dir 'SHA256SUMS')
$files = @('recovery-mic4-usb7-charge2.img','recovery_vbmeta-mic4-usb7-charge2-unlocked.img')
foreach ($file in $files) {
    $line = @($manifest | Where-Object { $_ -match ('^[a-f0-9]{64}  ' + [regex]::Escape($file) + '$') })
    if ($line.Count -ne 1) { throw 'Missing checksum' }
    if ((Get-FileHash -LiteralPath (Join-Path $dir $file)).Hash.ToLowerInvariant() -ne $line[0].Substring(0,64)) { throw 'Candidate checksum mismatch' }
}
$devices = & $fb devices
if (!($devices -match "^$serial\s")) { throw 'Expected tablet not in fastboot' }
& $fb -s $serial flash recovery (Join-Path $dir $files[0])
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta (Join-Path $dir $files[1])
if ($LASTEXITCODE -ne 0) { throw 'Vbmeta flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
