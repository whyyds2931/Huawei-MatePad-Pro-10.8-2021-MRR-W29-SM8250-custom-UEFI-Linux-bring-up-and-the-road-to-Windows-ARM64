param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\gravity-v17-hall-gyro-r2'
$recovery = Join-Path $dir 'recovery-gravity-v17-hall-gyro.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
$rollback = Join-Path $root 'out\gravity-v16-pmic-hid-modules'
function Hash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }
foreach ($pair in @(@($recovery, 'recovery-gravity-v17-hall-gyro.img'), @($vbmeta, 'recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img'))) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (Hash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
foreach ($f in @((Join-Path $rollback 'recovery-gravity-v16-pmic-hid-modules.img'), (Join-Path $rollback 'recovery_vbmeta-gravity-v16-pmic-hid-modules-unlocked.img'))) {
  if (-not (Test-Path $f)) { throw "v16 rollback file missing: $f" }
}
# fastboot writes progress to stderr, and 'Stop' would turn the first progress
# line into a terminating error that unwinds this script mid-transfer (leaving
# the USB endpoint wedged). Run native calls with stderr merged instead.
function Invoke-Fastboot {
  param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Args)
  $prev = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $output = & $fb @Args 2>&1
    $code = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $prev
  }
  $output | ForEach-Object { Write-Host "$_" }
  if ($code -ne 0) { throw "fastboot $($Args -join ' ') failed (exit $code)" }
  return $output
}

$devices = Invoke-Fastboot devices
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) { throw "expected tablet is not in fastboot`n$devices" }
Write-Host 'v17 hall/gyro package, hashes, and v16 rollback artifacts verified.'
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Add -ConfirmFlash to flash v17.'; exit 0 }
Invoke-Fastboot -s $serial flash recovery $recovery | Out-Null
Write-Host 'recovery written'
Invoke-Fastboot -s $serial flash recovery_vbmeta $vbmeta | Out-Null
Write-Host 'recovery_vbmeta written'
if ($Reboot) {
  Invoke-Fastboot -s $serial reboot | Out-Null
  Write-Host 'v17 flashed and reboot requested.'
} else { Write-Host 'v17 flashed; reboot not requested.' }
