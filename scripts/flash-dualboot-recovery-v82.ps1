param([switch]$ConfirmFlash)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out\dualboot-mrr-w29-v82'
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$recovery = Join-Path $candidate 'recovery-mrr-w29.img'
$vbmeta = Join-Path $candidate 'recovery_vbmeta-mrr-w29-unlocked.img'
$sumsFile = Join-Path $candidate 'DUALBOOT-SHA256SUMS'

function Get-PackagedHash([string]$name) {
    $line = Get-Content $sumsFile | Where-Object { $_ -match ('\s+\*?' + [regex]::Escape($name) + '$') }
    if (-not $line) { throw "hash for $name not found in $sumsFile" }
    return ($line -split '\s+')[0].ToLowerInvariant()
}

if (-not (Test-Path $recovery)) { throw "missing $recovery" }
if (-not (Test-Path $vbmeta)) { throw "missing $vbmeta" }
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Get-PackagedHash 'recovery-mrr-w29.img')) { throw 'v82 recovery hash mismatch.' }
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Get-PackagedHash 'recovery_vbmeta-mrr-w29-unlocked.img')) { throw 'v82 recovery_vbmeta hash mismatch.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in fastboot.' }
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Re-run with -ConfirmFlash to write v82 recovery/recovery_vbmeta.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed.' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v82 recovery FIT flashed; boot and patch were not written.'
