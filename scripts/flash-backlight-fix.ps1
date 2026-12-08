param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\arch-flash-arch-disp-v23-rt8555'
$recovery = Join-Path $dir 'recovery-arch-disp-v23-rt8555.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-arch-disp-v23-rt8555-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
$rollback = Join-Path $root 'out\arch-flash-arch-disp-v17'

function Hash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }

foreach ($pair in @(@($recovery, 'recovery-arch-disp-v23-rt8555.img'), @($vbmeta, 'recovery_vbmeta-arch-disp-v23-rt8555-unlocked.img'))) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (Hash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
Write-Host 'bundle hashes verified:'
Get-Content -LiteralPath $sums | ForEach-Object { Write-Host "  $_" }

foreach ($f in @((Join-Path $rollback 'recovery-arch-disp-v17.img'),
                 (Join-Path $rollback 'recovery_vbmeta-arch-disp-v17-unlocked.img'))) {
  if (-not (Test-Path $f)) { throw "v17 rollback file missing: $f" }
}
Write-Host "rollback ready: $rollback"
Write-Host ''
Write-Host 'v23-rt8555: kernel-only rebuild with the in-tree richtek,rt8555'
Write-Host 'backlight driver and a DTB backlight node at i2c-11 @ 0x31'
Write-Host '(enable-gpios = gpio10). The old ktz8866 @ 0x11 node is gone.'
Write-Host 'Ramdisk/header are byte-identical to arch-disp-v17.'
Write-Host ''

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
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) {
  throw "expected tablet is not in fastboot`n$devices"
}
if (-not $ConfirmFlash) {
  Write-Host 'Dry run only. Add -ConfirmFlash to write recovery and recovery_vbmeta.'
  exit 0
}

Invoke-Fastboot -s $serial flash recovery $recovery | Out-Null
Write-Host 'recovery written'
Invoke-Fastboot -s $serial flash recovery_vbmeta $vbmeta | Out-Null
Write-Host 'recovery_vbmeta written'
if ($Reboot) {
  Invoke-Fastboot -s $serial reboot | Out-Null
  Write-Host 'v23-rt8555 flashed and reboot requested.'
} else {
  Write-Host 'v23-rt8555 flashed; reboot not requested.'
}
