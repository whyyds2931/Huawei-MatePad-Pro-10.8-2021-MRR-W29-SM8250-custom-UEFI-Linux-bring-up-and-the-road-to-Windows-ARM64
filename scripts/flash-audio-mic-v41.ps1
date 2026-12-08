# Flash only the v41 microphone test pair; userdata is not formatted or mounted.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/candidate-v41-audio-mic'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$images = @(
    @{ Partition='patch'; File='mrr-w29-patch-v2.img' },
    @{ Partition='boot'; File='boot-uefi-v2.img' }
)
foreach ($item in $images) {
    $path = Join-Path $candidate $item.File
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing candidate image: $path" }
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
Write-Host 'v41 AFE vote fallback candidate flashed; userdata remains protected by v38 fallback.'
