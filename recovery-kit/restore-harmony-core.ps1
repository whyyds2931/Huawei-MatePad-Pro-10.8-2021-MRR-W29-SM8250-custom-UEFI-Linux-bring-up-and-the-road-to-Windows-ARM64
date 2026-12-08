[CmdletBinding()]
param(
    [switch]$ConfirmFlash,
    [string]$Serial = 'UDT6R21714000933',
    [string]$StockDir = 'E:\mrr-w29-backup\harmony-stock-3.0.0.300'
)

$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $kit 'preflight-dualboot.ps1') -Serial $Serial -StockDir $StockDir | Out-Host
if (-not $ConfirmFlash) { throw 'Read-only preflight passed. Re-run with -ConfirmFlash to write only stock boot and preload.' }

$fastboot = 'H:\matepad-linux\out\platform-tools\fastboot.exe'
$devices = (& $fastboot devices 2>$null) -join "`n"
if ($devices -notmatch [regex]::Escape($Serial)) { throw "Fastboot device not found: $Serial" }
foreach ($name in 'boot','preload') {
    $path = Join-Path $StockDir ($name + '.img')
    & $fastboot -s $Serial flash $name $path
    if ($LASTEXITCODE) { throw "$name flash failed" }
}
Write-Host 'HARMONY_CORE_RESTORED: only stock boot and preload were written; Linux recovery and userdata were preserved.'
