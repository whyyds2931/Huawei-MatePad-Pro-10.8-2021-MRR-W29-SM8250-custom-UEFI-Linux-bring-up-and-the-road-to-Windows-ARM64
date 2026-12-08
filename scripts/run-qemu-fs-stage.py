#!/usr/bin/env python3
"""Run one host-only filesystem stage against a fresh qcow2 overlay."""
import argparse
from pathlib import Path
import subprocess
import time
import shutil

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('stage', choices=['vendor-create', 'mainline-write', 'vendor-return', 'mainline-return', 'vendor-final', 'mainline-crash', 'vendor-recover', 'mainline-nested-create', 'mainline-nested-crash', 'vendor-nested-recover', 'mainline-nested-check', 'mainline-userdata-guard'])
p.add_argument('--backing', required=True)
p.add_argument('--output', required=True)
p.add_argument('--log', required=True)
a = p.parse_args()
lab = Path('/home/whyyds/mrr-fs-roundtrip-lab').resolve()
backing, output = (Path(value).resolve() for value in (a.backing, a.output))
if not backing.is_file() or backing.parent != lab or output.parent != lab or output.exists():
    p.error('Only regular fixture files and a fresh overlay inside the fixed host lab are accepted')
kernel = (Path('/home/whyyds/mrr-vendor-fs-qemu-build/arch/arm64/boot/Image')
          if a.stage.startswith('vendor-') else
          Path('/home/whyyds/matepad-linux-build/arch/arm64/boot/Image'))
subprocess.run(['qemu-img', 'create', '-f', 'qcow2', '-F',
                'raw' if backing.suffix == '.img' else 'qcow2',
                '-b', str(backing), str(output)], check=True)
command = ['qemu-system-aarch64', '-machine', 'virt', '-cpu', 'cortex-a57',
           '-m', '1536', '-smp', '2', '-display', 'none', '-monitor', 'none',
           '-serial', 'stdio', '-nic', 'none', '-no-reboot', '-kernel', str(kernel),
           '-initrd', str(lab/'initramfs.img'), '-append',
           f'console=ttyAMA0 rdinit=/init panic=5 mrr.stage={a.stage}',
           '-drive', f'if=none,file={output},format=qcow2,id=fixture',
           '-device', 'virtio-blk-device,drive=fixture,logical_block_size=4096,physical_block_size=4096']
log = Path(a.log)
# Poll an ext4 log: concurrent reads of an active DrvFS/NTFS log can return
# ENODATA. Copy the closed log to the requested destination even on failure.
active_log = output.with_suffix('.serial.log')
crash_injected = False
try:
    with active_log.open('xb') as stream:
        if a.stage.endswith('-crash'):
            process = subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT,
                                       stdin=subprocess.DEVNULL)
            try:
                deadline = time.monotonic() + 120
                while process.poll() is None and time.monotonic() < deadline:
                    if b'MRR_QEMU_CRASH_READY' in active_log.read_bytes():
                        process.kill()
                        process.wait(timeout=10)
                        crash_injected = True
                        break
                    time.sleep(0.1)
                if not crash_injected:
                    raise RuntimeError('Crash checkpoint not reached')
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=10)
        else:
            subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT,
                           stdin=subprocess.DEVNULL, check=True, timeout=240)
finally:
    if active_log.exists() and active_log.resolve() != log.resolve():
        shutil.copyfile(active_log, log)
if crash_injected:
    print(f'Injected host VM power loss after guest fsync: {log}')
    raise SystemExit(0)
result = active_log.read_text(errors='replace')
if f'MRR_QEMU_PASS:{a.stage}' not in result or 'MRR_QEMU_FAIL:' in result:
    raise SystemExit(f'Stage did not pass; inspect {log}')
print(f'PASS {a.stage}: {log}')
