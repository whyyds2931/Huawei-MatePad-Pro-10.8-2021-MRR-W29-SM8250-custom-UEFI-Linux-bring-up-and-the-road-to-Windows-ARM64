param([switch]$ConfirmFlash)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out\dualboot-mrr-w29-v61'
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$recovery = Join-Path $candidate 'recovery-mrr-w29.img'
$vbmeta = Join-Path $candidate 'recovery_vbmeta-mrr-w29-unlocked.img'
$recoverySha = '8f90b66975fdb82c572d2847b83195c986af6064250827766a23de7b402c1eb0'
$vbmetaSha = 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58'
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne $recoverySha) { throw 'v61 recovery hash mismatch.' }
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne $vbmetaSha) { throw 'v61 recovery_vbmeta hash mismatch.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in fastboot.' }
Write-Host 'This writes recovery and recovery_vbmeta only. boot, patch and userdata are untouched.'
if (-not $ConfirmFlash) { Write-Host 'Dry run only. Re-run with -ConfirmFlash to write.'; exit 0 }
& $fb -s $serial flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed.' }
& $fb -s $serial flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v61 stable-kernel recovery FIT flashed; boot and patch were not written.'
