#!/usr/bin/env python3
"""Pull a regular Linux diagnostic file in 4 KiB chunks, verifying SHA-256.

Requires pyserial and a running mrr-serial-shell. Uses only /run temporary files
on the tablet; never mounts or writes Android partitions.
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

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--port", required=True)
parser.add_argument("--source", required=True)
parser.add_argument("--output", required=True, type=Path)
args = parser.parse_args()
temporary = "/run/mrr-transfer-" + secrets.token_hex(8)


def command(port, text):
    token = secrets.token_hex(8)
    begin, end = f"MRR_B_{token}", f"MRR_E_{token}"
    line = (f"stty -echo -onlcr; printf '\\n{begin}\\n'; ( {text} ); "
            f"mrr_rc=$?; printf '\\n{end}:%s\\n' \"$mrr_rc\"\r")
    port.write(line.encode("ascii"))
    data = bytearray()
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        data.extend(port.read(max(1, min(port.in_waiting, 65536))))
        normalized = bytes(data).replace(b"\r\n", b"\n")
        match = re.search(rb"(?:^|\n)" + end.encode() + rb":(\d+)\n", normalized)
        if match:
            start = normalized.find(b"\n" + begin.encode() + b"\n")
            if start < 0 or int(match[1]):
                raise RuntimeError(normalized.decode(errors="replace"))
            return normalized[start + len(begin) + 2:match.start()]
    raise RuntimeError("Serial command timed out; transfer is unverified")


with serial.Serial(args.port, 115200, timeout=0.2, write_timeout=3) as port:
    if hasattr(port, "set_buffer_size"):
        port.set_buffer_size(rx_size=4 * 1024 * 1024, tx_size=65536)
    port.write(b"\r")
    time.sleep(0.3)
    port.read_all()
    try:
        source = shlex.quote(args.source)
        metadata = command(port, f"test -f {source} && cp {source} {temporary} && "
                           f"wc -c < {temporary} && sha256sum {temporary}").splitlines()
        size = int(metadata[0])
        expected = metadata[1].split()[0].decode()
        if not 0 <= size <= 16 * 1024 * 1024:
            raise RuntimeError("Diagnostic transfer is limited to 16 MiB")
        output = bytearray()
        for offset in range(0, size, 4096):
            encoded = command(port, f"dd if={temporary} bs=4096 skip={offset // 4096} "
                              "count=1 2>/dev/null | base64")
            chunk = base64.b64decode(b"".join(encoded.splitlines()), validate=True)
            if len(chunk) != min(4096, size - offset):
                raise RuntimeError(f"Short chunk at {offset}; not saving an unverified file")
            output.extend(chunk)
        actual = hashlib.sha256(output).hexdigest()
        if actual != expected:
            raise RuntimeError(f"SHA-256 mismatch: expected {expected}, received {actual}")
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(output)
        print(f"Verified {len(output)} bytes: {actual}; saved to {args.output}")
    finally:
        command(port, f"rm -f {temporary}; stty echo onlcr")
