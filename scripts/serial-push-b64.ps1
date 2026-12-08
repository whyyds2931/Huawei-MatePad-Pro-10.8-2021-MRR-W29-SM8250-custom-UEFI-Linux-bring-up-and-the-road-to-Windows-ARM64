param(
    [string]$Port = 'COM27',
    [Parameter(Mandatory=$true)][string]$File,
    [string]$Remote = '/tmp/push.b64',
    [int]$Chunk = 800
)

# Push a local file to the tablet over the USB CDC console as base64.
#
# Counterpart of serial-pull-b64.ps1.  Payload is base64 so the wire never
# carries control characters, and every chunk is appended inside single quotes
# so the shell cannot interpret anything.  The remote file is truncated first;
# the caller is responsible for decoding and verifying the hash.
#
# Keep Chunk <= 800: the console has shown command-echo overlap on longer
# lines, which silently truncated an earlier transfer.

$ErrorActionPreference = 'Stop'
$PromptPattern = 'MRR-W29#'

function Wait-Prompt($sp, [int]$timeoutMs) {
    $deadline = (Get-Date).AddMilliseconds($timeoutMs)
    $tail = New-Object System.Text.StringBuilder
    while ((Get-Date) -lt $deadline) {
        $t = $sp.ReadExisting()
        if ($t) {
            [void]$tail.Append($t)
            $s = $tail.ToString()
            if ($s.Length -gt 200) { $tail.Clear(); [void]$tail.Append($s.Substring($s.Length - 200)) }
            if ($s -match [regex]::Escape($PromptPattern)) {
                $sp.Write(([char]27) + '[1;1R')
                return $true
            }
        } else {
            Start-Sleep -Milliseconds 30
        }
    }
    return $false
}

$bytes = [System.IO.File]::ReadAllBytes($File)
$b64 = [Convert]::ToBase64String($bytes)

$sp = New-Object System.IO.Ports.SerialPort $Port, 115200, 'None', 8, 'One'
$sp.ReadTimeout = 300
$sp.WriteTimeout = 2000
try {
    $sp.Open()
    Start-Sleep -Milliseconds 300
    $sp.DiscardInBuffer()
    $sp.Write("`r")
    if (-not (Wait-Prompt $sp 6000)) { throw 'shell prompt not seen; is the tablet at a shell?' }

    $sp.Write(": > $Remote`r")
    if (-not (Wait-Prompt $sp 5000)) { throw 'could not truncate remote file' }

    $off = 0
    while ($off -lt $b64.Length) {
        $take = [Math]::Min($Chunk, $b64.Length - $off)
        $part = $b64.Substring($off, $take)
        $sp.Write("printf '%s' '$part' >> $Remote`r")
        if (-not (Wait-Prompt $sp 8000)) { throw "no prompt after chunk at offset $off" }
        $off += $take
        Write-Progress -Activity "pushing $File" -PercentComplete ([int](100 * $off / $b64.Length))
    }
    Write-Progress -Activity 'pushing' -Completed
    Write-Host "sent $($bytes.Length) bytes as $($b64.Length) base64 chars in $([Math]::Ceiling($b64.Length / $Chunk)) chunks -> $Remote"
    Write-Host "local sha256: $((Get-FileHash $File -Algorithm SHA256).Hash.ToLowerInvariant())"
} finally {
    try { if ($sp.IsOpen) { $sp.Close() } } catch { }
    $sp.Dispose()
}
