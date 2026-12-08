$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v59-audio-capture-flash'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v59.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = 'c419a1ca6687cbe1cdd222e9fd6b98e9059eafbe449bdeaaba8ecf5d81adfcb5'
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) { throw 'v59 boot hash mismatch; refusing to flash.' }
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) { throw 'v59 patch hash mismatch; refusing to flash.' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected tablet is not in Fastboot.' }
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'v59 boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v59 patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v59 capture test pair flashed; userdata, recovery and HarmonyOS were not touched.'
