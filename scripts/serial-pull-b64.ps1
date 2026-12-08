param(
    [string]$Port = 'COM27',
    [string]$B64File = '/tmp/mrr-pull.b64',
    [Parameter(Mandatory=$true)][int]$Size,
    [Parameter(Mandatory=$true)][string]$Output,
    [string]$Sha256B64 = '',
    [int]$Chunk = 900
)

# Pull an already-prepared base64 file from the tablet over the USB CDC console.
#
# Deliberately does NOT run gzip/redirection itself: the serial line has shown
# command-echo overlap that once redirected a stray marker into the target file.
# Prepare the .b64 in a separate session, verify size+sha there, then call this.
#
# Per chunk: wait for the prompt, discard input, send one line built from shell
# variables so the echoed command never contains the literal marker.

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
# The tablet's prompt ends with ESC[6n (cursor position request), so anchor on
# the prompt text only.  Answering the DSR keeps the shell from stalling.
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
                $sp.Write((( [char]27 ) + '[1;1R'))
                return $true
            }
        } else {
            Start-Sleep -Milliseconds 30
        }
    }
    return $false
}

function Read-Until($sp, [string]$marker, [int]$timeoutMs) {
    $sb = New-Object System.Text.StringBuilder
    $deadline = (Get-Date).AddMilliseconds($timeoutMs)
    while ((Get-Date) -lt $deadline) {
        $t = $sp.ReadExisting()
        if ($t) { [void]$sb.Append($t) }
        else { Start-Sleep -Milliseconds 25 }
        if ($sb.ToString().Contains($marker)) { break }
    }
    return $sb.ToString()
}

$outDir = Split-Path -Parent $Output
if ($outDir -and -not (Test-Path $outDir)) { New-Item -ItemType Directory -Path $outDir -Force | Out-Null }

$token = 'PULL' + (Get-Random -Minimum 100000 -Maximum 999999)
$sp = New-Object System.IO.Ports.SerialPort $Port, 115200, 'None', 8, 'One'
$sp.ReadTimeout = 300
$sp.WriteTimeout = 2000
# Must match serial-run.ps1: the CDC gadget does not echo or deliver data until
# the host asserts DTR/RTS.  Without these the shell prompt never appears and
# every chunk reads back empty (the 0/900 failure).
$sp.DtrEnable = $true
$sp.RtsEnable = $true
$sp.Encoding = [System.Text.Encoding]::ASCII
try {
    $sp.Open()
    Start-Sleep -Milliseconds 300
    $sp.DiscardInBuffer()
    $sp.Write("`r")
    if (-not (Wait-Prompt $sp 6000)) { throw 'shell prompt not seen; is the tablet at a shell?' }

    $sb = New-Object System.Text.StringBuilder
    $off = 0
    $fails = 0
    while ($off -lt $Size) {
        $take = [Math]::Min($Chunk, $Size - $off)
        $begin = "$token-$off-B"
        $end = "$token-$off-E"
        # The console swallows exactly one byte after every newline the device
        # emits (measured 2026-11-17: a 12-line burst lost 11 chars, a 10-line
        # burst 9, an unwrapped burst 1).  Put a sacrificial '#' after the
        # marker line so the loss lands on it, never on the payload.  '#' is not
        # in the base64 alphabet, so TrimStart('#') below is unambiguous.
        $sp.Write("mt=$token; mo=$off; printf '\n%s-%s-B\n#' `"`$mt`" `"`$mo`"; dd if=$B64File bs=1 skip=$off count=$take 2>/dev/null; printf '\n%s-%s-E\n' `"`$mt`" `"`$mo`"`r")
        $resp = Read-Until $sp $end 9000
        $i = $resp.IndexOf($begin)
        $j = $resp.IndexOf($end)
        $payload = ''
        if ($i -ge 0 -and $j -gt $i) {
            $payload = $resp.Substring($i + $begin.Length, $j - $i - $begin.Length).Replace("`r", '').Replace("`n", '')
            $payload = $payload.TrimStart('#')
        }
        if ($payload.Length -ne $take) {
            $fails++
            if ($fails -gt 3) { throw "chunk $off failed repeatedly (last got $($payload.Length)/$take)" }
            Write-Host "chunk $off short ($($payload.Length)/$take), retrying"
            [void](Wait-Prompt $sp 3000)
            continue
        }
        [void]$sb.Append($payload)
        $off += $take
        $fails = 0
        Write-Progress -Activity "pulling $B64File" -PercentComplete ([int](100 * $off / $Size))
    }
    Write-Progress -Activity 'pulling' -Completed

    $b64 = $sb.ToString()
    if ($b64.Length -ne $Size) { throw "assembled $($b64.Length), expected $Size" }

    $localHash = [BitConverter]::ToString(
        [System.Security.Cryptography.SHA256]::Create().ComputeHash(
            [System.Text.Encoding]::ASCII.GetBytes($b64))).Replace('-', '').ToLowerInvariant()
    if ($Sha256B64 -and $localHash -ne $Sha256B64.ToLowerInvariant()) {
        throw "sha256 mismatch: local $localHash, device $Sha256B64"
    }
    Write-Host "transfer sha256: $localHash"

    # Keep the raw base64 next to the output so a decode failure never forces
    # another 18-chunk serial transfer.
    [System.IO.File]::WriteAllText("$Output.b64", $b64, [System.Text.Encoding]::ASCII)

    $gz = [Convert]::FromBase64String($b64)
    $ms = New-Object System.IO.MemoryStream
    $ms.Write($gz, 0, $gz.Length)
    $ms.Position = 0
    $gzs = New-Object System.IO.Compression.GZipStream -ArgumentList @($ms, [System.IO.Compression.CompressionMode]::Decompress)
    $outMs = New-Object System.IO.MemoryStream
    $gzs.CopyTo($outMs)
    $gzs.Dispose()
    $bytes = $outMs.ToArray()
    [System.IO.File]::WriteAllBytes($Output, $bytes)
    Write-Host "saved $($bytes.Length) bytes -> $Output"
}
finally {
    if ($sp.IsOpen) { $sp.Close() }
    $sp.Dispose()
}
