[CmdletBinding()]
param(
    [switch]$ConfirmFlash,
    [string]$Serial = 'UDT6R21714000933',
    [string]$LinuxDir = 'H:\matepad-linux\out\arch-flash-consolidated-v12-usb-dual-probe60'
)

$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $kit 'preflight-dualboot.ps1') -Serial $Serial | Out-Host
if (-not $ConfirmFlash) { throw 'Read-only preflight passed. Re-run with -ConfirmFlash to write only recovery_vbmeta and recovery.' }

$fastboot = 'H:\matepad-linux\out\platform-tools\fastboot.exe'
$devices = (& $fastboot devices 2>$null) -join "`n"
if ($devices -notmatch [regex]::Escape($Serial)) { throw "Fastboot device not found: $Serial" }
$vbmeta = Join-Path $LinuxDir 'recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img'
$recovery = Join-Path $LinuxDir 'recovery-consolidated-v12-usb-dual-probe60.img'
& $fastboot -s $Serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE) { throw 'recovery_vbmeta flash failed' }
& $fastboot -s $Serial flash recovery $recovery
if ($LASTEXITCODE) { throw 'recovery flash failed' }
Write-Host 'LINUX_RECOVERY_FLASHED: only recovery_vbmeta and recovery were written.'

