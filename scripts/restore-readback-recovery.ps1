param([switch]$ConfirmFlash)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$serial = 'UDT6R21714000933'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$dir = Join-Path $root 'out/dualboot-readback'
$items = @(
  @{ Partition='recovery_vbmeta'; File=(Join-Path $dir 'recovery_vbmeta-current.img'); Sha='3dad70fb1552c27ddb16c6317f1717c79caa9a868b7c2fae4b8b63e5f4b368ec' },
  @{ Partition='recovery'; File=(Join-Path $dir 'recovery-current.img'); Sha='244e8d085697b10796bfea6502ea5e1494e546bde165258c26b835800c9b627c' }
)
if (-not (Test-Path -LiteralPath $fb)) { throw 'fastboot.exe not found' }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'Expected MRR-W29 is not in Fastboot.' }
foreach ($item in $items) {
  if (-not (Test-Path -LiteralPath $item.File)) { throw "Missing $($item.File)" }
  $actual = (Get-FileHash -LiteralPath $item.File -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $item.Sha) { throw "Backup hash mismatch for $($item.Partition): $actual" }
  Write-Host "$($item.Partition): $($item.File) ($actual)"
}
if (-not $ConfirmFlash) {
  Write-Host 'Dry run only. Re-run with -ConfirmFlash to restore these two partitions.'
  exit 0
}
foreach ($item in $items) {
  & $fb -s $serial flash $item.Partition $item.File
  if ($LASTEXITCODE -ne 0) { throw "Flash failed: $($item.Partition)" }
}
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'Reboot failed' }
Write-Host 'Known-good readback recovery and recovery_vbmeta restored; no other partition was written.'
