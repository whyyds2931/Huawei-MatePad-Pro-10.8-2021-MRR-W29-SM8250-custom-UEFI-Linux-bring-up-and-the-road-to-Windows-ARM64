$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v52-kona-built-in'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v52.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = 'a90cf68f5fdbf9b585c8bed1a7f30ee36a022c4ad43163d2019eeca6d703379f'
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) { throw 'v52 boot hash mismatch; refusing to flash.' }
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) { throw 'v52 patch hash mismatch; refusing to flash.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in Fastboot.' }
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'v52 boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v52 patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v52 Kona built-in audio/microphone pair flashed; userdata unchanged.'
