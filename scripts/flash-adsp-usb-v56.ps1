$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v56-adsp-usb'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v56.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = '03b0dc9af1ec47bc4782dd61f1d9e7bcd3bf10532c76ec2bd36b452a0526306d'
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) { throw 'v56 boot hash mismatch; refusing to flash.' }
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) { throw 'v56 patch hash mismatch; refusing to flash.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in Fastboot.' }
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'v56 boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v56 patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v56 ADSP-only + USB gadget pair flashed; userdata unchanged.'
