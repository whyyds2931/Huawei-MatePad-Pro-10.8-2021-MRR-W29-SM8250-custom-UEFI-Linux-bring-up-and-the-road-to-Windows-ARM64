param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\arch-flash-arch-disp-v23-audio3'
$recovery = Join-Path $dir 'recovery-v23-audio3.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-v23-audio3-unlocked.img'
$rollback = Join-Path $root 'out\arch-flash-arch-disp-v22-pullup2'
$expectedRecovery = 'afe02417e47e4ba862330c85a9605634f56f57632fac0b072c766f80915f773b'
$expectedVbmeta = 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58'

if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta)) {
  if (-not (Test-Path $f)) { throw "missing: $f" }
}
foreach ($f in @((Join-Path $rollback 'recovery-arch-disp-v22-pullup2.img'),
                 (Join-Path $rollback 'recovery_vbmeta-arch-disp-v22-pullup2-unlocked.img'))) {
  if (-not (Test-Path $f)) { throw "rollback file missing: $f" }
}

$actualRecovery = (Get-FileHash -LiteralPath $recovery -Algorithm SHA256).Hash.ToLowerInvariant()
$actualVbmeta = (Get-FileHash -LiteralPath $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualRecovery -ne $expectedRecovery) { throw "recovery hash mismatch: $actualRecovery" }
if ($actualVbmeta -ne $expectedVbmeta) { throw "vbmeta hash mismatch: $actualVbmeta" }
Write-Host "v23-audio hashes verified: recovery=$actualRecovery vbmeta=$actualVbmeta"
Write-Host "rollback ready: $rollback"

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
  Write-Host 'Dry run only. Re-run with -ConfirmFlash to write v23-audio3.'
  exit 0
}

Invoke-Fastboot -s $serial flash recovery $recovery | Out-Null
Invoke-Fastboot -s $serial flash recovery_vbmeta $vbmeta | Out-Null
Write-Host 'v23-audio3 recovery and recovery_vbmeta written successfully.'
if ($Reboot) {
  Invoke-Fastboot -s $serial reboot | Out-Null
  Write-Host 'v23-audio3 reboot requested.'
}
