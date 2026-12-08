# Flash only the v37 userdata-mount fallback candidate after the tablet is in
# Fastboot. This does not format userdata and does not restore an old backup.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v37-userdata-fallback'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v2.img'; Hash='1d1c0a85c5768a2f0236b724ad363d2dda1b835cdc6aff20619d4b10aab8c5fa' },
    @{ Partition='boot'; File='boot-uefi-v2.img'; Hash='9ba4cc2e8e0f08c192016f9b929479be57d6edb90c268583d497fe8c24c30a14' }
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
Write-Host 'v37 userdata fallback candidate flashed; userdata is never formatted.'
