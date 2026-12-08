[CmdletBinding()]
param(
    [string]$Source = 'H:\matepad-linux\QCTool_ParReadback_2026.01.23_17.07.43.369 (2)\images',
    [string]$Destination = 'E:\mrr-w29-backup\harmony-stock-3.0.0.300'
)

$ErrorActionPreference = 'Stop'
$files = @(
    'boot.img', 'preload.img', 'super.img', 'version.img', 'preas.img', 'preavs.img',
    'recovery.img', 'recovery_ramdisk.img', 'recovery_vendor.img', 'recovery_vbmeta.img',
    'erecovery.img', 'erecovery_ramdisk.img', 'erecovery_vendor.img', 'erecovery_vbmeta.img',
    'dtbo.img', 'vbmeta.img', 'vbmeta_system.img', 'vbmeta_vendor.img', 'vbmeta_odm.img',
    'vbmeta_cust.img', 'vbmeta_hw_product.img', 'patch.img', 'reserved1.img',
    'rawprogram0.xml', 'rawprogram1.xml', 'rawprogram2.xml', 'rawprogram3.xml',
    'rawprogram4.xml', 'rawprogram5.xml', 'gpt_main0.bin', 'gpt_main1.bin',
    'gpt_main2.bin', 'gpt_main3.bin', 'gpt_main4.bin', 'gpt_main5.bin',
    'gpt_backup0.bin', 'gpt_backup1.bin', 'gpt_backup2.bin', 'gpt_backup3.bin',
    'gpt_backup4.bin', 'gpt_backup5.bin'
)

if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
    throw "Stock image directory is missing: $Source"
}
New-Item -ItemType Directory -Path $Destination -Force | Out-Null

$entries = foreach ($name in $files) {
    $sourceFile = Join-Path $Source $name
    if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) {
        throw "Required stock input is missing: $sourceFile"
    }
    $destinationFile = Join-Path $Destination $name
    if (-not (Test-Path -LiteralPath $destinationFile) -or
        (Get-Item -LiteralPath $destinationFile).Length -ne (Get-Item -LiteralPath $sourceFile).Length) {
        Copy-Item -LiteralPath $sourceFile -Destination $destinationFile -Force
    }
    $sourceHash = (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $destinationHash = (Get-FileHash -LiteralPath $destinationFile -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sourceHash -ne $destinationHash) { throw "SHA256 mismatch: $name" }
    [pscustomobject]@{ name = $name; bytes = (Get-Item -LiteralPath $sourceFile).Length; sha256 = $sourceHash }
}

$manifest = [pscustomobject]@{
    source = $Source
    destination = $Destination
    verified_at = (Get-Date).ToString('o')
    package = 'MRR-W29 3.0.0.300 C00E200 Android 12 rescue baseline'
    entries = $entries
}
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Destination 'stock-manifest.json') -Encoding utf8
Write-Host "STOCK_BASELINE_READY files=$($entries.Count) destination=$Destination"

