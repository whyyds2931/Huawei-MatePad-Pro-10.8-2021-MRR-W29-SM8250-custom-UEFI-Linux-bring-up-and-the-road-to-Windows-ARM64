#!/usr/bin/env python3
"""Upload to a new /run file in short checked chunks, then verify whole SHA256.

Does not execute uploads or write persistent partitions. Requires pyserial.
"""
import argparse
import base64
import hashlib
from pathlib import Path
import re
import secrets
import shlex
import time
import serial

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--port', required=True)
p.add_argument('--source', type=Path, required=True)
p.add_argument('--destination', required=True)
a = p.parse_args()
if not re.fullmatch(r'/run/[a-zA-Z0-9_.-]+', a.destination):
    p.error('destination must be a direct child of /run with a simple filename')
data = a.source.read_bytes()
if len(data) > 16 * 1024 * 1024:
    p.error('upload limited to 16 MiB')
tmp = '/run/mrr-upload-' + secrets.token_hex(8)

def command(port, cmd):
    token = secrets.token_hex(8)
    start, end = 'MRR_B_' + token, 'MRR_E_' + token
    line = (f"stty -echo -onlcr; printf '\\n{start}\\n'; ( {cmd} ); "
            f"rc=$?; printf '\\n{end}:%s\\n' \"$rc\"\r")
    port.write(line.encode('ascii'))
    received = bytearray()
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        received.extend(port.read(max(1, min(port.in_waiting, 65536))))
        raw = bytes(received).replace(b'\r\n', b'\n')
        match = re.search(rb'(?:^|\n)' + end.encode() + rb':(\d+)\n', raw)
        if match:
            begin = raw.find(b'\n' + start.encode() + b'\n')
            if begin < 0 or int(match[1]):
                raise RuntimeError(raw.decode(errors='replace'))
            return raw[begin + len(start) + 2:match.start()].strip()
    raise RuntimeError('Upload timed out; destination has not been committed')

with serial.Serial(a.port, 115200, timeout=0.05, write_timeout=3) as port:
    port.write(b'\r')
    time.sleep(0.3)
    port.read_all()
    try:
        dest = shlex.quote(a.destination)
        command(port, f'test ! -e {dest} && test ! -L {dest} && (set -C; : > {tmp})')
        # Keep the entire command below N_TTY's 4096-byte canonical line limit.
        for offset in range(0, len(data), 1536):
            chunk = data[offset:offset + 1536]
            encoded = base64.b64encode(chunk).decode('ascii')
            count = command(port, f"printf '%s' '{encoded}' | base64 -d >> {tmp}; wc -c < {tmp}")
            if int(count) != offset + len(chunk):
                raise RuntimeError('Short upload chunk')
        digest = command(port, f'sha256sum {tmp}').split()[0].decode()
        if digest != hashlib.sha256(data).hexdigest():
            raise RuntimeError('Upload SHA256 mismatch')
        # Hard link gives no-overwrite semantics even if another writer races.
        command(port, f'ln {tmp} {dest}')
        print(f'Verified {len(data)} bytes: {digest}; saved to {a.destination}')
    finally:
        command(port, f'rm -f {tmp}; stty echo onlcr')
