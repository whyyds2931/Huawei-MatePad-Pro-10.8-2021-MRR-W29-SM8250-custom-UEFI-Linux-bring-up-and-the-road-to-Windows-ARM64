param(
    [string]$Port = 'COM27',
    [int]$Baud = 115200,
    [int]$Seconds = 120,
    [string]$Out = '',
    [switch]$Flush
)

$ErrorActionPreference = 'Stop'

if (-not $Out) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $Out = Join-Path (Split-Path -Parent $PSScriptRoot) "logs\serial-capture-$stamp.bin"
}
$outDir = Split-Path -Parent $Out
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }

$sp = New-Object System.IO.Ports.SerialPort $Port, $Baud, 'None', 8, 'One'
$sp.ReadTimeout = 200
$sp.WriteTimeout = 500
$sp.DtrEnable = $true
$sp.RtsEnable = $true
$sp.Encoding = [System.Text.Encoding]::ASCII

Write-Host "capturing $Port @ $Baud -> $Out"

$fs = [System.IO.File]::Create($Out)
$sw = New-Object System.IO.StreamWriter $fs
$sw.AutoFlush = $true

$deadline = (Get-Date).AddSeconds($Seconds)
$total = 0
$lastData = Get-Date

try {
    $sp.Open()
    # Force the reader thread to start by touching BytesToRead once.
    $null = $sp.BytesToRead
    while ((Get-Date) -lt $deadline) {
        try {
            $chunk = $sp.ReadExisting()
        } catch [TimeoutException] {
            $chunk = ''
        }
        if ($chunk -and $chunk.Length -gt 0) {
            $sw.Write($chunk)
            $total += $chunk.Length
            $lastData = Get-Date
        } else {
            Start-Sleep -Milliseconds 50
        }
    }
} finally {
    try { if ($sp.IsOpen) { $sp.Close() } } catch { }
    $sp.Dispose()
    $sw.Flush()
    $sw.Close()
    $fs.Close()
}

Write-Host "captured $total chars in $Seconds s (last data: $($lastData.ToString('HH:mm:ss')))"
Write-Host "file: $Out"
