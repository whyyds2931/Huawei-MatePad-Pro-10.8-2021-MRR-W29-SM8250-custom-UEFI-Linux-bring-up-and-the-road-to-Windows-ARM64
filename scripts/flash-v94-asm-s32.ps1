param([switch]$ConfirmFlash,[switch]$Reboot)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fb=Join-Path $root 'out\platform-tools\fastboot.exe'
$serial='UDT6R21714000933'
$candidate=Join-Path $root 'out\v94-asm-s32'
$recovery=Join-Path $candidate 'recovery-v94-asm-s32.img'
$vbmeta=Join-Path $candidate 'recovery_vbmeta-v94-asm-s32-unlocked.img'
$sums=Join-Path $candidate 'SHA256SUMS'
foreach($f in @($fb,$recovery,$vbmeta,$sums)){if(-not(Test-Path -LiteralPath $f)){throw "missing $f"}}
function Hash([string]$name){$line=Get-Content -LiteralPath $sums|Where-Object{$_ -match ('\s+'+[regex]::Escape($name)+'$')};if(-not $line){throw "missing hash $name"};return ($line -split '\s+')[0].ToLowerInvariant()}
if((Get-FileHash -LiteralPath $recovery -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Hash 'recovery-v94-asm-s32.img')){throw 'recovery hash mismatch'}
if((Get-FileHash -LiteralPath $vbmeta -Algorithm SHA256).Hash.ToLowerInvariant() -ne (Hash 'recovery_vbmeta-v94-asm-s32-unlocked.img')){throw 'vbmeta hash mismatch'}
$devices=& $fb devices
if(-not($devices -match ('^'+[regex]::Escape($serial)+'\s'))){throw "tablet not in fastboot`n$devices"}
Write-Host 'v93 hashes and fastboot identity verified.'
if(-not $ConfirmFlash){Write-Host 'Dry run only';exit 0}
& $fb -s $serial flash recovery $recovery
if($LASTEXITCODE -ne 0){throw 'recovery flash failed'}
& $fb -s $serial flash recovery_vbmeta $vbmeta
if($LASTEXITCODE -ne 0){throw 'vbmeta flash failed'}
if($Reboot){& $fb -s $serial reboot;if($LASTEXITCODE -ne 0){throw 'reboot failed'};Write-Host 'v93 flashed and reboot requested.'}else{Write-Host 'v93 flashed; reboot not requested.'}