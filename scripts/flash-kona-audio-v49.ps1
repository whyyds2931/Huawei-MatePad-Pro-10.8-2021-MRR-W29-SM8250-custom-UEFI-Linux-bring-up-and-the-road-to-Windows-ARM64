$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v49-kona-audio-package'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v49-stack.img'; Hash='f307cbf669f7bee837dc98f097018b8fa2156bd1e57d57e3cb327bb52f6f00c8' },
    @{ Partition='boot'; File='boot-uefi-v2.img'; Hash='9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a' }
)
foreach ($item in $images) {
    $path = Join-Path $candidate $item.File
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing candidate image: $path" }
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
Write-Host 'v50 Kona audio dependency candidate flashed; boot and patch updated, userdata and HarmonyOS were not touched.'
