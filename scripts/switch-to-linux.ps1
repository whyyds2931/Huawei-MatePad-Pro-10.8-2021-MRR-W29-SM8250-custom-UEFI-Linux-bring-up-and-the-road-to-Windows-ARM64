# Switch a connected MRR-W29 from HarmonyOS to the hardware-validated v18 Linux menu.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$serial = 'UDT6R21714000933'
$adb = Join-Path $root 'out/platform-tools/adb.exe'
$fastboot = Join-Path $root 'out/platform-tools/fastboot.exe'
$candidate = Join-Path $root 'out/candidate-v18-menu-keys'
$patch = Join-Path $candidate 'mrr-w29-patch-v2.img'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
if (-not (Test-Path $patch) -or -not (Test-Path $boot)) { throw 'v18 artifacts are missing' }
$state = (& $adb -s $serial get-state 2>$null).Trim()
if ($state -ne 'device') { throw 'Unlock the tablet and authorize ADB first' }
& $adb -s $serial reboot bootloader
Start-Sleep -Seconds 8
if (-not ((& $fastboot devices) -match [regex]::Escape($serial))) { throw 'Fastboot device not found' }
& $fastboot -s $serial flash patch $patch
& $fastboot -s $serial flash boot $boot
& $fastboot -s $serial reboot
Write-Host 'v18 Linux menu flashed. Select Linux Desktop with volume keys and power.'
