$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/stable-v1-no-auto-return'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-no-auto-return.img'
$bootSha = 'c844f33ff1be26c0a973e99e54da1d950851476d12f101c23429b8d317b44a24'
$patchSha = 'f0f178d60afb59e771503f0b9a8995529e3dffb465ed7da08cc6f11b9c4c7d81'

if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) {
    throw 'no-auto-return boot hash mismatch; refusing to flash.'
}
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) {
    throw 'no-auto-return patch hash mismatch; refusing to flash.'
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected MRR-W29 is not in Fastboot.'
}
& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'no-auto-return boot flash failed; reboot was not requested.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'no-auto-return patch flash failed; reboot was not requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'no-auto-return reboot failed.' }
Write-Host 'No-auto-return UEFI flashed; userdata and HarmonyOS partitions were not modified.'
