# Restore the verified stock boot image. Does not erase userdata or other partitions.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$serial = 'UDT6R21714000933'
$adb = Join-Path $root 'out/platform-tools/adb.exe'
$fastboot = Join-Path $root 'out/platform-tools/fastboot.exe'
$stock = Join-Path $root 'out/preflash-v2/boot.img'
$expected = 'FDF40CB51D9EBF95708E0E832EF37F5F80AC2F555DC09DF4A7D8888E52D28A53'
if (-not (Test-Path $stock)) { throw 'verified stock boot is missing' }
if ((Get-FileHash $stock -Algorithm SHA256).Hash -ne $expected) { throw 'stock boot hash mismatch' }
$state = (& $adb -s $serial get-state 2>$null).Trim()
if ($state -eq 'device') { & $adb -s $serial reboot bootloader; Start-Sleep -Seconds 8 }
if (-not ((& $fastboot devices) -match [regex]::Escape($serial))) { throw 'Fastboot device not found' }
& $fastboot -s $serial flash boot $stock
& $fastboot -s $serial reboot
Write-Host 'Verified stock boot restored. Userdata and partition layout were not modified.'
