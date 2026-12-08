param(
    [string]$Port = 'COM27',
    [int]$Baud = 115200,
    [Parameter(Mandatory = $true)][string]$Command,
    [int]$Seconds = 6,
    [string]$Marker = 'MRR-W29#'
)

$ErrorActionPreference = 'Stop'

$sp = New-Object System.IO.Ports.SerialPort $Port, $Baud, 'None', 8, 'One'
$sp.ReadTimeout = 200
$sp.WriteTimeout = 1000
$sp.DtrEnable = $true
$sp.RtsEnable = $true
$sp.Encoding = [System.Text.Encoding]::ASCII

$sp.Open()
try {
    # Drain whatever the prompt left behind.
    $null = $sp.ReadExisting()
    Start-Sleep -Milliseconds 150

    $sp.Write("$Command" + "`r")

    $sb = New-Object System.Text.StringBuilder
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        try { $chunk = $sp.ReadExisting() } catch [TimeoutException] { $chunk = '' }
        if ($chunk -and $chunk.Length -gt 0) {
            [void]$sb.Append($chunk)
            # Stop early once the prompt comes back after the command echo.
            $text = $sb.ToString()
            $idx = $text.LastIndexOf($Marker)
            if ($idx -gt ($Command.Length + 2)) {
                $tail = $text.Substring($idx)
                if ($tail.Length -le ($Marker.Length + 8)) { break }
            }
        } else {
            Start-Sleep -Milliseconds 40
        }
    }
    $out = $sb.ToString()
} finally {
    try { if ($sp.IsOpen) { $sp.Close() } } catch { }
    $sp.Dispose()
}

# Strip CR, keep LF so the text reads naturally.
$out -replace "`r", ''
