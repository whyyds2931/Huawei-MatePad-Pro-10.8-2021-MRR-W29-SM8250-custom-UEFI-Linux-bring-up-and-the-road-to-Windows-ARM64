# Flash only the v30 SmartPA audio test patch.  The stock boot backup inside the image and
# Android userdata are left untouched; the existing UEFI boot image is reused.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v35-audio'
$patch = Join-Path $candidate 'mrr-w29-patch-v2.img'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$sha = '73efeddac3c170ca11e2e22511a3f154f3d2209b31596d5e2c6ae3c958f3311f'
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sha) {
    throw 'v30 patch hash mismatch; refusing to flash.'
}
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
if (-not (Test-Path -LiteralPath $boot)) {
    $boot = Join-Path $root 'out/candidate-v28-adsp/boot-uefi-v2.img'
}
if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) {
    throw 'UEFI boot hash mismatch; refusing to flash.'
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected tablet is not in Fastboot.'
}
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'UEFI boot flash failed; no reboot requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'patch flash failed; no reboot requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'reboot failed.' }
Write-Host 'v35 UEFI boot and SmartPA audio/key patch flashed; userdata was not changed.'
