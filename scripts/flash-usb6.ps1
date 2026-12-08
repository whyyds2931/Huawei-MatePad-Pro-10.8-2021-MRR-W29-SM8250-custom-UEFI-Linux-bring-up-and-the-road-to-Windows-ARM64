param([Parameter(Mandatory=$true)][ValidateSet('phy-probe','superspeed','native-speed')][string]$Stage)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$tag = "mic4-usb6-$Stage"
$dir = Join-Path $env:USERPROFILE "matepad-usb6/$tag"
$rollback = Join-Path $env:USERPROFILE 'matepad-mic4/recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img'
if ((Get-FileHash -LiteralPath $rollback -Algorithm SHA256).Hash.ToLowerInvariant() -ne '0b92bd0755d08334e36a9f3faec8168aaf0524e7f6a1286a34fb5a3bb86592ec') { throw 'Verified mic4 rollback mismatch' }
$files = @("recovery-$tag.img", "recovery_vbmeta-$tag-unlocked.img")
$manifest = Get-Content -LiteralPath (Join-Path $dir 'SHA256SUMS')
foreach ($file in $files) {
    $line = @($manifest | Where-Object { $_ -match ('^[a-f0-9]{64}  ' + [regex]::Escape($file) + '$') })
    if ($line.Count -ne 1) { throw "Missing checksum: $file" }
    $hash = (Get-FileHash -LiteralPath (Join-Path $dir $file) -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne $line[0].Substring(0,64)) { throw "Checksum mismatch: $file" }
}
$devices = & $fb devices
if (!($devices -match "^$serial\s")) {
    & ssh -i "$env:USERPROFILE/.ssh/mrr-usb-repair" -o "UserKnownHostsFile=$env:USERPROFILE/.ssh/mrr-usb-known-hosts" -o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=5 root@10.56.143.64 'sync; systemctl reboot --reboot-argument=bootloader'
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        Start-Sleep -Seconds 1
        $devices = & $fb devices
        if ($devices -match "^$serial\s") { break }
    }
}
if (!($devices -match "^$serial\s")) { throw 'Expected tablet did not enter fastboot' }
& $fb -s $serial flash recovery (Join-Path $dir $files[0])
if ($LASTEXITCODE -ne 0) { throw 'Recovery flash failed' }
& $fb -s $serial flash recovery_vbmeta (Join-Path $dir $files[1])
if ($LASTEXITCODE -ne 0) { throw 'Vbmeta flash failed' }
& $fb -s $serial reboot recovery
if ($LASTEXITCODE -ne 0) { throw 'Recovery reboot failed' }
