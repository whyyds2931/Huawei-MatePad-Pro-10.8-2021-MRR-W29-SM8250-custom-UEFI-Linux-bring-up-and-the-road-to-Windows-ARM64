param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\gravity-v2'
$recovery = Join-Path $dir 'recovery-gravity-v2.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-gravity-v2-unlocked.img'
$sums = Join-Path $dir 'SHA256SUMS'

function PackagedHash([string]$name) {
    $line = Get-Content -LiteralPath $sums | Where-Object { $_ -match ('/' + [regex]::Escape($name) + '$') }
    if (-not $line) { throw "hash missing for $name" }
    ($line -split '\s+')[0].ToLowerInvariant()
}
if (-not (Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach ($f in @($recovery, $vbmeta, $sums)) { if (-not (Test-Path $f)) { throw "missing: $f" } }
foreach ($pair in @(@($recovery, 'recovery-gravity-v2.img'), @($vbmeta, 'recovery_vbmeta-gravity-v2-unlocked.img'))) {
    $actual = (Get-FileHash -LiteralPath $pair[0] -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne (PackagedHash $pair[1])) { throw "hash mismatch: $($pair[1])" }
}
$devices = & $fb devices
if (-not ($devices -match ('^' + [regex]::Escape($serial) + '\s'))) { throw "expected tablet is not in fastboot`n$devices" }
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Add -ConfirmFlash to flash gravity-v2.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'gravity-v2 recovery flash failed; vbmeta not written' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'gravity-v2 recovery_vbmeta flash failed' }
if ($Reboot) { & $fb -s $serial reboot; if ($LASTEXITCODE -ne 0) { throw 'reboot failed' } }
Write-Host ('gravity-v2 flashed; reboot=' + $Reboot)
