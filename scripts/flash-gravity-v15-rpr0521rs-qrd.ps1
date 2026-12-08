param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\gravity-v15-rpr0521rs-qrd'
$recovery = Join-Path $dir 'recovery-gravity-v15-rpr0521rs-qrd.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
$rollback = Join-Path $root 'out\gravity-v14-proximity-enable'
function Hash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }
foreach ($pair in @(@($recovery, 'recovery-gravity-v15-rpr0521rs-qrd.img'), @($vbmeta, 'recovery_vbmeta-gravity-v15-rpr0521rs-qrd-unlocked.img'))) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (Hash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
foreach ($f in @((Join-Path $rollback 'recovery-gravity-v14-proximity-enable.img'), (Join-Path $rollback 'recovery_vbmeta-gravity-v14-proximity-enable-unlocked.img'))) {
  if (-not (Test-Path $f)) { throw "v14 rollback file missing: $f" }
}
$devices = & $fb devices
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) { throw "expected tablet is not in fastboot`n$devices" }
Write-Host 'v15 package, hashes, and v14 rollback artifacts verified.'
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Add -ConfirmFlash to flash v15.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'v15 recovery flash failed; vbmeta was not written' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'v15 recovery_vbmeta flash failed' }
if ($Reboot) {
  & $fb -s $serial reboot
  if ($LASTEXITCODE -ne 0) { throw 'v15 reboot failed' }
  Write-Host 'v15 flashed and reboot requested.'
} else { Write-Host 'v15 flashed; reboot not requested.' }
