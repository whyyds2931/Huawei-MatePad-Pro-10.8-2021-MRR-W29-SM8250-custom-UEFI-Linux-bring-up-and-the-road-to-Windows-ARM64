$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out/mic4-smp2p13'
$rollback = Join-Path $env:USERPROFILE 'matepad-otg10/mic4-otg10/recovery-mic4-otg10.img'
if ((Get-FileHash -LiteralPath $rollback).Hash.ToLowerInvariant() -ne '18720166219a0145540aac3c5ee995e8fa475a026df00e6e32adf53cbffdc217') { throw 'Rollback mismatch' }
$audit = Get-Content -Raw -LiteralPath (Join-Path $dir 'manifest.json') | ConvertFrom-Json
if (!$audit.baseline_audit.all_bytes_identical_except_gnu_build_id) { throw 'Baseline audit missing' }
$manifest = Get-Content -LiteralPath (Join-Path $dir 'SHA256SUMS')
$files = @('recovery-mic4-smp2p13.img','recovery_vbmeta-mic4-smp2p13-unlocked.img')
foreach ($file in $files) {
    $line = @($manifest | Where-Object { $_ -match ('^[a-f0-9]{64}  ' + [regex]::Escape($file) + '$') })
    if ($line.Count -ne 1) { throw "Missing checksum: $file" }
    if ((Get-FileHash -LiteralPath (Join-Path $dir $file)).Hash.ToLowerInvariant() -ne $line[0].Substring(0,64)) { throw "Candidate mismatch: $file" }
}
if (!((& $fb devices) -match "^$serial\s")) { throw 'Tablet is not in fastboot' }
& $fb -s $serial flash recovery (Join-Path $dir $files[0])
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta (Join-Path $dir $files[1])
if ($LASTEXITCODE -ne 0) { throw 'Vbmeta flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
