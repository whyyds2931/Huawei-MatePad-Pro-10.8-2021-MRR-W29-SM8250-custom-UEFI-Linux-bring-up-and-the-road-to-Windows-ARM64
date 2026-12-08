param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out/arch-flash-dual-sync6-primary-audio1'
$recovery = Join-Path $dir 'recovery-dual-sync6-primary-audio1.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-dual-sync6-primary-audio1-unlocked.img'
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne '49e298a3a8baf087e44bd457bdf70168e8c9efe7705db137a3ba325f12b6a512') { throw 'recovery hash mismatch' }
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58') { throw 'vbmeta hash mismatch' }
$rollback = Join-Path $root 'out/arch-flash-arch-disp-v23-rt8555-dual-sync6'
foreach ($name in @('recovery-arch-disp-v23-rt8555-dual-sync6.img', 'recovery_vbmeta-arch-disp-v23-rt8555-dual-sync6-unlocked.img')) {
    if (!(Test-Path (Join-Path $rollback $name))) { throw "missing rollback $name" }
}
$devices = & $fb devices
if ($LASTEXITCODE -ne 0 -or !($devices -match "^$serial\s")) { throw 'expected tablet is not in fastboot' }
if (!$ConfirmFlash) { Write-Output 'Hashes verified; dry run only.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed' }
if ($Reboot) {
    & $fb -s $serial reboot recovery
    if ($LASTEXITCODE -ne 0) { throw 'reboot recovery failed' }
}
