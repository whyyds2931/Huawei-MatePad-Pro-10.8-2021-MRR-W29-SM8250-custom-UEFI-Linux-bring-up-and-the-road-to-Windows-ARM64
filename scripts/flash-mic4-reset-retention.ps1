param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $env:USERPROFILE 'matepad-mic4'
$recovery = Join-Path $dir 'recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-dual-sync6-primary-audio1-sleepfix1-mic4-unlocked.img'
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne '0b92bd0755d08334e36a9f3faec8168aaf0524e7f6a1286a34fb5a3bb86592ec') { throw 'recovery hash mismatch' }
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58') { throw 'vbmeta hash mismatch' }
$rollback = Join-Path $root 'out/arch-flash-dual-sync6-primary-audio1-sleepfix1/recovery-dual-sync6-primary-audio1-sleepfix1.img'
if ((Get-FileHash $rollback -Algorithm SHA256).Hash.ToLowerInvariant() -ne '56157152ef4ec28cc6096c91e7f186317fa4645907c25577af32876cf8f2fb94') { throw 'rollback hash mismatch' }
if (!$ConfirmFlash) { Write-Output 'Candidate and rollback hashes verified; dry run only.'; exit 0 }
$devices = & $fb devices
if ($LASTEXITCODE -ne 0 -or !($devices -match "^$serial\s")) { throw 'expected tablet is not in fastboot' }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed' }
if ($Reboot) {
    & $fb -s $serial reboot recovery
    if ($LASTEXITCODE -ne 0) { throw 'recovery reboot failed' }
}
