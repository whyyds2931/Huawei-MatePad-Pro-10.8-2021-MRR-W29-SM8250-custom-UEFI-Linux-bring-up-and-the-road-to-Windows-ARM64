$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v61-permanent'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$boot = Join-Path $candidate 'boot-uefi-v2.img'
$patch = Join-Path $candidate 'mrr-w29-patch-v61.img'
$bootSha = 'c844f33ff1be26c0a973e99e54da1d950851476d12f101c23429b8d317b44a24'
$patchSha = 'e2bd23fb1ecede92c4e5d061291d586e72279561436590a00697dc88020a552a'

if ((Get-FileHash -LiteralPath $boot -Algorithm SHA256).Hash.ToLowerInvariant() -ne $bootSha) {
    throw 'v61 boot hash mismatch; refusing to flash.'
}
if ((Get-FileHash -LiteralPath $patch -Algorithm SHA256).Hash.ToLowerInvariant() -ne $patchSha) {
    throw 'v61 patch hash mismatch; refusing to flash.'
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected MRR-W29 is not in Fastboot.'
}

& $fb -s $serial flash boot $boot
if ($LASTEXITCODE -ne 0) { throw 'v61 boot flash failed; patch was not attempted.' }
& $fb -s $serial flash patch $patch
if ($LASTEXITCODE -ne 0) { throw 'v61 patch flash failed; reboot was not requested.' }
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'v61 reboot failed.' }
Write-Host 'v61 permanent UEFI+patch flashed; userdata and HarmonyOS partitions were not modified.'
