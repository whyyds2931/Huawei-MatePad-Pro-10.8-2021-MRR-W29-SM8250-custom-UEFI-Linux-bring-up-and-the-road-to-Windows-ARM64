param(
  [switch]$ConfirmFlash
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$out = Join-Path $root 'out\dualboot-mrr-w29'
$fb = Get-ChildItem (Join-Path $root 'out') -Recurse -Filter fastboot.exe | Select-Object -First 1
if (-not $fb) { throw 'fastboot.exe not found under out/' }
$recovery = Join-Path $out 'recovery-mrr-w29.img'
$vbmeta = Join-Path $out 'recovery_vbmeta-mrr-w29-unlocked.img'
if (-not (Test-Path $recovery) -or -not (Test-Path $vbmeta)) { throw 'dual-boot recovery artifacts are missing' }
$dev = & $fb.FullName devices
if ($LASTEXITCODE -ne 0 -or -not ($dev -match 'fastboot')) { throw 'no fastboot device detected' }
# fastboot prints getvar results on stderr even on success.  PowerShell 7
# turns native stderr into terminating errors when ErrorActionPreference=Stop,
# so temporarily allow that expected output through and validate the text.
$savedErrorAction = $ErrorActionPreference
try {
  $ErrorActionPreference = 'Continue'
  $product = (& $fb.FullName getvar product 2>&1 | Out-String)
  $unlocked = (& $fb.FullName getvar unlocked 2>&1 | Out-String)
} finally {
  $ErrorActionPreference = $savedErrorAction
}
if ($product -notmatch 'product: kona') { throw "unexpected product: $product" }
if ($unlocked -notmatch 'unlocked: yes') { throw 'device is not unlocked' }
Write-Host "Recovery: $recovery ($((Get-Item $recovery).Length) bytes)"
Write-Host "VBMeta:   $vbmeta ($((Get-Item $vbmeta).Length) bytes)"
Write-Host 'This writes recovery and recovery_vbmeta only. boot, patch and userdata are untouched.'
if (-not $ConfirmFlash) {
  Write-Host 'Dry run complete. Re-run with -ConfirmFlash to perform the two writes.'
  exit 0
}
& $fb.FullName flash recovery $recovery
if ($LASTEXITCODE -ne 0) { throw 'recovery flash failed' }
& $fb.FullName flash recovery_vbmeta $vbmeta
if ($LASTEXITCODE -ne 0) { throw 'recovery_vbmeta flash failed after recovery write' }
Write-Host 'Flash completed. No automatic restore or userdata formatting was performed.'
Write-Host 'Use fastboot reboot to enter the recovery menu; do not select a direct Android chainload entry.'
