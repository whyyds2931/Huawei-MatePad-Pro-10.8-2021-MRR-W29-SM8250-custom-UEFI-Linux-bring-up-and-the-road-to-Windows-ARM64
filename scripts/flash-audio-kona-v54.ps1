$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v54-usb-stable'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v54.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = '113180dae8ab74a2f852a954d64da398e117b5deec43e5998856669b757f62c5'
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) { throw 'v54 boot hash mismatch; refusing to flash.' }
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) { throw 'v54 patch hash mismatch; refusing to flash.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in Fastboot.' }
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'v54 boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v54 patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v54 stable USB gadget + Kona built-in audio pair flashed; userdata unchanged.'
