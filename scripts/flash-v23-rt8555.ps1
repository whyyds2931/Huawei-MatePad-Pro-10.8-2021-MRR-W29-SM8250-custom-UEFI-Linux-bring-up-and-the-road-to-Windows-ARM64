param([switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\arch-flash-arch-disp-v23-rt8555'
$recovery = Join-Path $dir 'recovery-arch-disp-v23-rt8555.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-arch-disp-v23-rt8555-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
$rollback = Join-Path $root 'out\arch-flash-arch-disp-v23-audio2'

if (-not (Test-Path -LiteralPath $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) {
  if (-not (Test-Path -LiteralPath $f)) { throw "missing: $f" }
}
function ExpectedHash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  return (($line -split '\s+')[0]).ToLowerInvariant()
}
foreach ($pair in @(
  @($recovery, 'recovery-arch-disp-v23-rt8555.img'),
  @($vbmeta, 'recovery_vbmeta-arch-disp-v23-rt8555-unlocked.img')
)) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (ExpectedHash $pair[1])) { throw "hash mismatch: $($pair[1]) ($actual)" }
}
foreach ($f in @(
  (Join-Path $rollback 'recovery-v23-audio2.img'),
  (Join-Path $rollback 'recovery_vbmeta-v23-audio2-unlocked.img')
)) {
  if (-not (Test-Path -LiteralPath $f)) { throw "rollback file missing: $f" }
}

$devices = & $fb devices 2>&1
if ($LASTEXITCODE -ne 0 -or -not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) {
  throw "expected tablet is not in fastboot`n$devices"
}
Write-Host "fastboot target $serial verified"
Write-Host "rollback ready: $rollback"
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed; reboot not requested' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed; reboot not requested' }
Write-Host 'v23-rt8555 recovery and recovery_vbmeta written successfully.'
if ($Reboot) {
  & $fb -s $serial reboot
  if ($LASTEXITCODE -ne 0) { throw 'reboot failed' }
  Write-Host 'v23-rt8555 reboot requested.'
}
