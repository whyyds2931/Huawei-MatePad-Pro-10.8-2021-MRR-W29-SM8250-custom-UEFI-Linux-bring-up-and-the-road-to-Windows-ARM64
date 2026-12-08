# Flash v38 GPU test with userdata-safe desktop fallback.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v38-gpu-userdata-fallback'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v2.img'; Hash='af31bb4a5cd184702c3bc2ec288df41c560b008efe2f5280e773626c7e4c242e' },
    @{ Partition='boot'; File='boot-uefi-v2.img'; Hash='9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a' }
)
foreach ($item in $images) {
    $path = Join-Path $candidate $item.File
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $item.Hash) {
        throw "Hash mismatch: $path. Refusing to flash a changed candidate."
    }
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'The expected tablet must be in Fastboot first.'
}
foreach ($item in $images) {
    & $fb -s $serial flash $item.Partition (Join-Path $candidate $item.File)
    if ($LASTEXITCODE -ne 0) { throw "Flash failed: $($item.Partition). No reboot requested." }
}
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'Reboot failed.' }
Write-Host 'v38 GPU candidate flashed; userdata remains protected by RO+OverlayFS fallback.'
