[CmdletBinding()]
param(
    [string]$Serial = 'UDT6R21714000933',
    [string]$LinuxDir = 'H:\matepad-linux\out\arch-flash-consolidated-v12-usb-dual-probe60',
    [string]$StockDir = 'E:\mrr-w29-backup\harmony-stock-3.0.0.300'
)

$ErrorActionPreference = 'Stop'
$fastboot = 'H:\matepad-linux\out\platform-tools\fastboot.exe'
$checks = @(
    @{ Path=(Join-Path $LinuxDir 'recovery-consolidated-v12-usb-dual-probe60.img'); Bytes=100663296; Sha='f178361099ab187321f8678554ca29507a440f9805fcdfa31763318a81518f64' },
    @{ Path=(Join-Path $LinuxDir 'recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img'); Bytes=1048576; Sha='fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58' }
)
foreach ($check in $checks) {
    $item = Get-Item -LiteralPath $check.Path
    if ($item.Length -ne $check.Bytes) { throw "Size mismatch: $($check.Path)" }
    $hash = (Get-FileHash -LiteralPath $check.Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $check.Sha) { throw "SHA256 mismatch: $($check.Path)" }
}

$stockManifest = Join-Path $StockDir 'stock-manifest.json'
if (-not (Test-Path -LiteralPath $stockManifest)) { throw "Stock manifest missing: $stockManifest" }
$stock = Get-Content -LiteralPath $stockManifest -Raw | ConvertFrom-Json
foreach ($entry in $stock.entries) {
    $path = Join-Path $StockDir $entry.name
    $item = Get-Item -LiteralPath $path
    if ($item.Length -ne $entry.bytes) { throw "Stock size mismatch: $path" }
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $entry.sha256) { throw "Stock SHA256 mismatch: $path" }
}

$attached = (& $fastboot devices 2>$null) -join "`n"
$device = if ($attached -match [regex]::Escape($Serial)) { 'fastboot-present' } else { 'not-connected' }
[pscustomobject]@{
    result = 'PASS'
    device = $device
    serial = $Serial
    linux_pair_verified = $true
    stock_files_verified = $stock.entries.Count
    writes_performed = 0
} | ConvertTo-Json

