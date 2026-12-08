$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/stable-v1'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v1.img'
$bootSha = '9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a'
$patchSha = 'f0f178d60afb59e771503f0b9a8995529e3dffb465ed7da08cc6f11b9c4c7d81'

if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) {
    throw 'stable-v1 boot hash mismatch; refusing to flash.'
}
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) {
    throw 'stable-v1 patch hash mismatch; refusing to flash.'
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected MRR-W29 is not in Fastboot.'
}

& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'stable-v1 boot flash failed; reboot was not requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'stable-v1 patch flash failed; reboot was not requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'stable-v1 reboot failed.' }
Write-Host 'stable-v1 boot+patch flashed; userdata and HarmonyOS partitions were not modified.'
