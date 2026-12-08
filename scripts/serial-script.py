#!/usr/bin/env python3
"""Run a shell script (file) on the device over USB serial, save the transcript.

Same framing as scripts/serial-command.py but the command text comes from a
file, which avoids Windows shell quoting of multi-line arguments.
"""
import argparse
import secrets
import sys
import time
from pathlib import Path

import serial

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(errors="replace")

p = argparse.ArgumentParser()
p.add_argument("--port", default="COM27")
p.add_argument("--script", required=True)
p.add_argument("--output", required=True)
p.add_argument("--timeout", type=float, default=30)
a = p.parse_args()

body = Path(a.script).read_text(encoding="utf-8").replace("\r\n", "\n").strip()
token = secrets.token_hex(8)
begin, end = f"MRR_BEGIN_{token}", f"MRR_END_{token}"
command = (
    f"stty -echo -onlcr; printf '\\n{begin}\\n'; "
    f"( {body}\n); mrr_rc=$?; "
    f"printf '\\n{end}:%s\\n' \"$mrr_rc\"; stty echo onlcr\r"
)

data = bytearray()
with serial.Serial(a.port, 115200, timeout=0.2, write_timeout=5) as port:
    if hasattr(port, "set_buffer_size"):
        port.set_buffer_size(rx_size=8 * 1024 * 1024, tx_size=65536)
    port.write(b"\r")
    time.sleep(0.3)
    data.extend(port.read_all())
    port.write(command.encode("ascii"))
    deadline = time.monotonic() + a.timeout
    match = None
    norm = bytes(data)
    while time.monotonic() < deadline:
        data.extend(port.read(max(1, min(port.in_waiting, 65536))))
        norm = bytes(data).replace(b"\r\n", b"\n")
        match = __import__("re").search(rb"(?:^|\n)" + end.encode() + rb":(\d+)\n", norm)
        if match:
            break

out = Path(a.output)
out.parent.mkdir(parents=True, exist_ok=True)
out.with_suffix(out.suffix + ".raw").write_bytes(data)
if not match:
    tail = norm[-2000:].decode("utf-8", "replace")
    raise SystemExit(f"No completion marker (timeout {a.timeout}s). Tail:\n{tail}")

start = norm.find(b"\n" + begin.encode() + b"\n")
if start < 0:
    raise SystemExit("Missing start marker; raw transcript saved.")
payload = norm[start + len(begin) + 2:match.start()]
out.write_bytes(payload)
print(payload.decode("utf-8", "replace"))
sys.exit(int(match[1]))
