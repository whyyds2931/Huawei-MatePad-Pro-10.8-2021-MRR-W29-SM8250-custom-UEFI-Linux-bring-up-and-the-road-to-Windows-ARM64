param([switch]$ConfirmFlash)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out\dualboot-mrr-w29-v89-tdm-backend'
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$recovery = Join-Path $candidate 'recovery-mrr-w29.img'
$vbmeta = Join-Path $candidate 'recovery_vbmeta-mrr-w29-unlocked.img'
$sumsFile = Join-Path $candidate 'DUALBOOT-SHA256SUMS'
function Get-PackagedHash([string]$name) {
    $line = Get-Content $sumsFile | Where-Object { $_ -match ('\s+\*?' + [regex]::Escape($name) + '$') }
    if (-not $line) { throw "hash for $name not found" }
    return ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $recovery) -or -not (Test-Path $vbmeta)) { throw 'v89 images missing' }
if ((Get-FileHash -LiteralPath $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Get-PackagedHash 'recovery-mrr-w29.img')) { throw 'v89 recovery hash mismatch' }
if ((Get-FileHash -LiteralPath $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Get-PackagedHash 'recovery_vbmeta-mrr-w29-unlocked.img')) { throw 'v89 vbmeta hash mismatch' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'tablet is not in fastboot' }
if (-not $ConfirmFlash) { Write-Host 'Dry run only'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed' }
Write-Host 'v89 TDM backend fix flashed and rebooted'
