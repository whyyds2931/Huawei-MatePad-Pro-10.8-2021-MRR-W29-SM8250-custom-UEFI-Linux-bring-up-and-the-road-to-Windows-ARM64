param([switch]$ConfirmFlash)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out\dualboot-mrr-w29-v65'
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$recovery = Join-Path $candidate 'recovery-mrr-w29.img'
$vbmeta = Join-Path $candidate 'recovery_vbmeta-mrr-w29-unlocked.img'
$recoverySha = '7434705c4a31a2ec166ee941f694cb22cab96bf8e49329e4e11438cc3d6f5f3c'
$vbmetaSha = 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58'
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne $recoverySha) { throw 'v65 recovery hash mismatch.' }
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne $vbmetaSha) { throw 'v65 recovery_vbmeta hash mismatch.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in fastboot.' }
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Re-run with -ConfirmFlash to write recovery/recovery_vbmeta.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed.' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v65 stable-kernel + LPASS-LPI initramfs recovery FIT flashed; boot and patch were not written.'
