param([switch]$ConfirmFlash, [switch]$Reboot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fb = Join-Path $root 'out\platform-tools\fastboot.exe'
$serial = 'UDT6R21714000933'
$dir = Join-Path $root 'out\v23-audio4'
$recovery = Join-Path $dir 'recovery-v23-audio4.img'
$vbmeta = Join-Path $dir 'recovery_vbmeta-v23-audio4-unlocked.img'
$er = '2046c8e7c36acfa8ac4ab802a04c0f0fe812e710db750dfbe6c61f485eef8508'
$ev = 'fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58'
if (!(Test-Path $fb)) { throw "fastboot missing: $fb" }
foreach($f in @($recovery,$vbmeta)){if(!(Test-Path $f)){throw "missing: $f"}}
if ((Get-FileHash $recovery -Algorithm SHA256).Hash.ToLower() -ne $er){throw 'recovery hash mismatch'}
if ((Get-FileHash $vbmeta -Algorithm SHA256).Hash.ToLower() -ne $ev){throw 'vbmeta hash mismatch'}
$d = & $fb devices 2>&1
if (-not ($d -match ('^'+[regex]::Escape($serial)+'\s'))){throw "tablet not in fastboot`n$d"}
if (!$ConfirmFlash){Write-Host 'dry run; use -ConfirmFlash'; exit 0}
& $fb -s $serial flash recovery $recovery
if($LASTEXITCODE){throw 'recovery flash failed'}
& $fb -s $serial flash recovery_vbmeta $vbmeta
if($LASTEXITCODE){throw 'vbmeta flash failed'}
if($Reboot){& $fb -s $serial reboot}
