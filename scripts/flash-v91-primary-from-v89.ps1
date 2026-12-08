param(
    [switch]$ConfirmFlash,
    [switch]$Reboot
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out\v90-primary\retry-primary-from-v89'
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$recovery = Join-Path $candidate 'recovery-v91-primary-from-v89.img'
$vbmeta = Join-Path $candidate 'recovery_vbmeta-v91-primary-from-v89-unlocked.img'
$sumsFile = Join-Path $candidate 'SHA256SUMS'

function Get-PackagedHash([string]$name) {
    $line = Get-Content -LiteralPath $sumsFile |
        Where-Object { $_ -match ('\s+\*?' + [regex]::Escape($name) + '$') }
    if (-not $line) { throw "hash for $name not found" }
    return ($line -split '\s+')[0].ToLowerInvariant()
}

if (-not (Test-Path -LiteralPath $fb)) { throw "fastboot missing: $fb" }
if (-not (Test-Path -LiteralPath $recovery) -or -not (Test-Path -LiteralPath $vbmeta)) {
    throw 'v91 recovery or recovery_vbmeta image missing'
}
if ((Get-FileHash -LiteralPath $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne
    (Get-PackagedHash 'recovery-v91-primary-from-v89.img')) {
    throw 'v91 recovery hash mismatch'
}
if ((Get-FileHash -LiteralPath $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne
    (Get-PackagedHash 'recovery_vbmeta-v91-primary-from-v89-unlocked.img')) {
    throw 'v91 recovery_vbmeta hash mismatch'
}

$devices = & $fb devices
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw "expected tablet $serial is not in fastboot`n$devices"
}

Write-Host 'v91 package and hashes verified.'
if (-not $ConfirmFlash) {
    Write-Host 'Dry run only. Add -ConfirmFlash to write recovery and recovery_vbmeta.'
    exit 0
}

& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'v91 recovery flash failed; vbmeta was not written' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'v91 recovery_vbmeta flash failed' }

if ($Reboot) {
    & $fb -s $serial reboot
    if ($LASTEXITCODE -ne 0) { throw 'v91 reboot failed' }
    Write-Host 'v91 Primary package flashed and reboot requested.'
} else {
    Write-Host 'v91 Primary package flashed; reboot not requested.'
}
