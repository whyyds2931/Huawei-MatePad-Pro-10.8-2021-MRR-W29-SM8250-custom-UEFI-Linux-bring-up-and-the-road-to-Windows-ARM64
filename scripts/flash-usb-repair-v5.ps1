param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\usb-repair-v5'
$recovery = Join-Path $dir 'recovery-usb-repair-v5.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-usb-repair-v5-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
function Hash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }
foreach ($pair in @(@($recovery, 'recovery-usb-repair-v5.img'), @($vbmeta, 'recovery_vbmeta-usb-repair-v5-unlocked.img'))) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (Hash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
$devices = & $fb devices
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) { throw "expected tablet is not in fastboot`n$devices" }
Write-Host 'v5 package and hashes verified; only recovery/recovery_vbmeta are targeted.'
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Add -ConfirmFlash to flash v5.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'v5 recovery flash failed; vbmeta was not written' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'v5 recovery_vbmeta flash failed' }
if ($Reboot) {
  & $fb -s $serial reboot
  if ($LASTEXITCODE -ne 0) { throw 'v5 reboot failed' }
  Write-Host 'v5 flashed and reboot requested.'
} else { Write-Host 'v5 flashed; reboot not requested.' }
