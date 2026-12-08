param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\arch-flash-arch-v4'
$recovery = Join-Path $dir 'recovery-arch-v4.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-arch-v4-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'
$rollback = Join-Path $root 'out\gravity-v17-hall-gyro-r2'

function Hash([string]$name) {
  $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('\s' + [regex]::Escape($name) + '$') }
  if (-not $line) { throw "hash missing: $name" }
  ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }

foreach ($pair in @(@($recovery, 'recovery-arch-v4.img'), @($vbmeta, 'recovery_vbmeta-arch-v4-unlocked.img'))) {
  $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne (Hash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
Write-Host 'arch-v4 bundle hashes verified:'
Get-Content -LiteralPath $sums | ForEach-Object { Write-Host "  $_" }

# The rollback target must be on disk before the boot payload is touched.
foreach ($f in @((Join-Path $rollback 'recovery-gravity-v17-hall-gyro.img'),
                 (Join-Path $rollback 'recovery_vbmeta-gravity-v17-hall-gyro-unlocked.img'))) {
  if (-not (Test-Path $f)) { throw "v17 rollback file missing: $f" }
}
Write-Host "rollback ready: $rollback (gravity-v17-hall-gyro-r2)"
Write-Host ''
Write-Host 'arch-v4 carries the permanent touch fix (mrr-start-desktop re-resolves'
Write-Host 'the GT7382 eventN every boot), the r7 writable userdata module (append-'
Write-Host 'journal gate that returned -117), and 9814 rebuilds of f2fs_mrr_ro.ko'
Write-Host 'and overlay.ko so the read-only fallback also works on this kernel.'
Write-Host 'The Arch branch still only runs when /data/mrr-linux/arch-boot.cfg says'
Write-Host 'ARCH_BOOT=enabled; enable it with: /bin/mrr-arch-boot enable-oneshot'
Write-Host ''

# fastboot writes its progress to stderr. With $ErrorActionPreference = 'Stop'
# the very first progress line raises NativeCommandError, which unwinds the
# script while fastboot is still mid-transfer and leaves the USB endpoint
# wedged. Every native call therefore runs with stderr merged and a checked
# exit code instead of relying on the error stream.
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
  Write-Host 'arch-v4 flashed and reboot requested.'
} else {
  Write-Host 'arch-v4 flashed; reboot not requested.'
}
