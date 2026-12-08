$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot; $candidate = Join-Path $root 'out/candidate-v48-audio-adsp-mic'
$fb = Join-Path $root 'out/platform-tools/fastboot.exe'; $serial = 'UDT6R21714000933'
foreach ($name in @('mrr-w29-patch-v2.img','boot-uefi-v2.img')) { if (-not (Test-Path (Join-Path $candidate $name))) { throw "Missing candidate image: $name" } }
if (-not ((& $fb devices) -match ('^' + [regex]::Escape($serial) + '\s'))) { throw 'The expected tablet must be in Fastboot first.' }
& $fb -s $serial flash patch (Join-Path $candidate 'mrr-w29-patch-v2.img'); if ($LASTEXITCODE -ne 0) { throw 'Flash failed: patch' }
& $fb -s $serial flash boot (Join-Path $candidate 'boot-uefi-v2.img'); if ($LASTEXITCODE -ne 0) { throw 'Flash failed: boot' }
& $fb -s $serial reboot; if ($LASTEXITCODE -ne 0) { throw 'Reboot failed.' }
Write-Host 'v48 ADSP-only microphone candidate flashed; userdata and HarmonyOS were not touched.'



