# Flash the v27 radio and ADSP candidate pair from Fastboot.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v27-radios'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v2.img'; Hash='c8328c48e56738c3347c6d7b217c99463d2f7572bb205601016a1458c7c25482' },
    @{ Partition='boot'; File='boot-uefi-v2.img'; Hash='9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a' }
)
foreach ($item in $images) {
    $path = Join-Path $candidate $item.File
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $item.Hash) {
        throw "Hash mismatch: $path. Refusing to flash a changed/unverified pair."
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
Write-Host 'v27 radio and ADSP candidate flashed; userdata is not mounted by this image.'
