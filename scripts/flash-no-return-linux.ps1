$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$candidate = Join-Path $root 'out/no-return-linux-menu-fix'
$readback = Join-Path $root 'out/dualboot-readback'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'
$serial = 'UDT6R21714000933'
$sumFile = Join-Path $candidate 'SHA256SUMS'
$fvList = Join-Path $candidate 'FVMAIN.Fv.txt'
$menuConf = Join-Path $candidate 'simpleinit.uefi.conf'
if (-not (Test-Path -LiteralPath $fvList) -or
    -not (Select-String -LiteralPath $fvList -Pattern '6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1' -Quiet) -or
    (Select-String -LiteralPath $fvList -Pattern 'DEF1BB3D-78B1-49CD-A169-C2A8D8FFD906' -Quiet)) {
    throw 'no-return UEFI is stale: rebuild it with MrrHarmonyApp and without AutoReturnDxe'
}
if (-not (Test-Path -LiteralPath $menuConf) -or
    -not (Select-String -LiteralPath $menuConf -Pattern 'boot.configs.harmonyos.mode = "efi"' -Quiet)) {
    throw 'no-return menu config is stale: HarmonyOS must use the explicit EFI action'
}
$sums = @{}
if (Test-Path -LiteralPath $sumFile) {
    foreach ($line in Get-Content -LiteralPath $sumFile) {
        if ($line -match '^([0-9a-fA-F]{64})\s+(.+)$') { $sums[$Matches[2].Trim()] = $Matches[1].ToLowerInvariant() }
    }
}
$files = @(
    @{ Partition = 'recovery_vbmeta'; Name = (Join-Path $readback 'recovery_vbmeta-current.img'); Sha256 = '3dad70fb1552c27ddb16c6317f1717c79caa9a868b7c2fae4b8b63e5f4b368ec' },
    @{ Partition = 'recovery';       Name = (Join-Path $readback 'recovery-current.img');       Sha256 = '244e8d085697b10796bfea6502ea5e1494e546bde165258c26b835800c9b627c' },
    @{ Partition = 'boot';     Name = (Join-Path $candidate 'boot-uefi-v2.img');       Sha256 = $sums['boot-uefi-v2.img'] },
    @{ Partition = 'patch';    Name = (Join-Path $candidate 'mrr-w29-patch.img');       Sha256 = $sums['mrr-w29-patch.img'] },
    @{ Partition = 'reserved1';Name = (Join-Path $candidate 'reserved1-no-return.img'); Sha256 = $sums['reserved1-no-return.img'] }
)
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) {
    throw 'Expected MRR-W29 is not in Fastboot.'
}
foreach ($item in $files) {
    $path = $item.Name
    if (-not (Test-Path -LiteralPath $path)) { throw "Missing $path" }
    if ([string]::IsNullOrWhiteSpace($item.Sha256)) { throw "No recorded SHA-256 for $path" }
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $item.Sha256) { throw "Hash mismatch for $($item.Name): $actual" }
    & $fb -s $serial flash $item.Partition $path
    if ($LASTEXITCODE -ne 0) { throw "Flash failed: $($item.Partition); no reboot requested." }
}
& $fb -s $serial reboot
if ($LASTEXITCODE -ne 0) { throw 'Reboot failed.' }
Write-Host 'Stock recovery/vbmeta restored, then no-return UEFI + patch + synchronized reserved1 flashed.'
