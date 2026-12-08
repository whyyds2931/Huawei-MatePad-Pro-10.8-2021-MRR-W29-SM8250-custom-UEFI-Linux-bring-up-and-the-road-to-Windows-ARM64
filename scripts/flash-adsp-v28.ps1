# Flash only the verified v28 test pair; preserve userdata.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v28-adsp'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v2.img'; Hash='9b4a17838ac2b41d1a33ac0ca2ca42f09d291b0264730d04e65807d7055d22d4' },
    @{ Partition='boot'; File='boot-uefi-v2.img'; Hash='9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a' }
)
foreach ($item in $images) {
    $path = Join-Path $candidate $item.File
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $item.Hash) {
        throw "Hash mismatch: $path"
    }
}
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected tablet is not in Fastboot.'
}
foreach ($item in $images) {
    & $fb -s $serial flash $item.Partition (Join-Path $candidate $item.File)
    if ($LASTEXITCODE -ne 0) { throw "Flash failed: $($item.Partition); no reboot requested." }
}
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'Reboot failed.' }
Write-Host 'v28 flashed; userdata remains unmounted in this diagnostic image.'
