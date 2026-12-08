#!/usr/bin/env python3
"""Framed upload to RAM; SHA256 and no-overwrite publication, no execution."""
import argparse
import hashlib
from pathlib import Path
import re
import secrets
import struct
import time
import zlib
import serial

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--port', required=True)
p.add_argument('--source', type=Path, required=True)
p.add_argument('--destination', required=True)
a = p.parse_args()
if not re.fullmatch(
    r'(?:/run/[a-zA-Z0-9_.-]+|/run/android-data-rw/mrr-linux/[a-zA-Z0-9_.-]+)',
    a.destination,
):
    p.error('destination must be a simple /run file or an mrr-linux userdata file')
size = a.source.stat().st_size
if not 0 < size <= 4 * 1024**3:
    p.error('size must be 1 byte through 4 GiB')
with a.source.open('rb') as source:
    digest = hashlib.file_digest(source, 'sha256').hexdigest()
temporary = '/run/mrr-upload-' + secrets.token_hex(8)

def wait_line(port, expected, timeout=40):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        line = port.readline().strip()
        if line == expected:
            return
        if line.startswith(b'MRR_RAW_END:1'):
            raise RuntimeError('Receiver aborted and removed the partial RAM file')
    raise RuntimeError(f'Timed out waiting for {expected!r}; receiver state unknown')

with serial.Serial(a.port, 115200, timeout=1, write_timeout=30) as port:
    if hasattr(port, 'set_buffer_size'):
        port.set_buffer_size(rx_size=1024*1024, tx_size=1024*1024)
    port.write(b'\r')
    time.sleep(.3)
    port.read_all()
    shell_ready = 'MRR_SHELL_READY_' + secrets.token_hex(8)
    # The receiver is part of the initramfs and lives in /bin.  Older notes
    # used /run, which made the fast path time out even though COM27 was
    # healthy.
    command = (f'stty -echo -onlcr; receiver=/bin/mrr-serial-receive; '
               f'[ -x "$receiver" ] || receiver=/run/mrr-serial-receive; '
               f'"$receiver" {temporary} {size}; '
               f'stty -echo -onlcr; echo {shell_ready}\r')
    port.write(command.encode('ascii'))
    wait_line(port, b'MRR_RAW_READY')
    start = time.monotonic()
    done = 0
    with a.source.open('rb') as source:
        sequence = 0
        while chunk := source.read(65536):
            frame = struct.pack('!III', sequence, len(chunk), zlib.crc32(chunk)) + chunk
            if port.write(frame) != len(frame):
                raise RuntimeError('Short serial write')
            wait_line(port, f'ACK {sequence}'.encode())
            done += len(chunk)
            sequence += 1
            if sequence % 256 == 0:
                print(f'{done}/{size} bytes, {done/(time.monotonic()-start)/1024:.0f} KiB/s', flush=True)
    wait_line(port, b'MRR_RAW_END:0')
    # stty can flush input; do not queue the verification command until the
    # shell has completed its terminal-mode restoration after the receiver.
    wait_line(port, shell_ready.encode())
    marker = 'MRR_PUBLISHED_' + secrets.token_hex(8)
    # Only a verified complete temporary file can acquire the requested name.
    # The receiver deliberately writes only /run/mrr-upload-* files.  For a
    # userdata destination, copy to an adjacent .partial file, verify again,
    # then rename inside the same filesystem before releasing the RAM copy.
    if a.destination.startswith('/run/android-data-rw/'):
        partial = a.destination + '.partial'
        publish = (
            f'test ! -e {a.destination} && test ! -e {partial} '
            f'&& cp {temporary} {partial} '
            f"&& test \"$(sha256sum {partial} | cut -d ' ' -f 1)\" = {digest} "
            f'&& mv {partial} {a.destination} && rm {temporary}'
        )
    else:
        publish = f'ln {temporary} {a.destination} && rm {temporary}'
    command = (f"test \"$(sha256sum {temporary} | cut -d ' ' -f 1)\" = {digest} "
               f"&& {publish} && printf '\\n{marker}\\n'; stty echo onlcr\r")
    port.write(command.encode('ascii'))
    wait_line(port, marker.encode(), timeout=90)
    print(f'Verified {size} bytes SHA256={digest}; {a.destination}; '
          f'{time.monotonic()-start:.1f}s')
