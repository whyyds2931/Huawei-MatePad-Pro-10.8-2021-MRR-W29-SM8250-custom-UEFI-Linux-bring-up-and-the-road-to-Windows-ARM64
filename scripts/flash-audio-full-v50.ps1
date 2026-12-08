$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v50-audio-full'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v2.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = '6b2b7291c2c396980a0c26dd895294d987ae406dcca53f00b0dd13f2428de267'
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) { throw 'v50 boot hash mismatch; refusing to flash.' }
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) { throw 'v50 patch hash mismatch; refusing to flash.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in Fastboot.' }
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'UEFI boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v50 patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v50 MRR Primary-TDM/WCD938x audio candidate flashed; userdata was not changed.'
