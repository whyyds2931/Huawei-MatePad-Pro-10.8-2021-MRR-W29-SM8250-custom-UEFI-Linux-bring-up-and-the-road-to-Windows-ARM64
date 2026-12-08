#!/usr/bin/env python3
"""Run a diagnostic shell command over the already identified Linux USB serial.

Requires pyserial. Does not discover ports, flash devices, or reboot implicitly.
"""
import argparse
from pathlib import Path
import re
import secrets
import sys
import time
import serial

# Windows consoles may use GBK while Linux diagnostics contain UTF-8.
# Keep the saved bytes exact; only replace unrepresentable console glyphs.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(errors="replace")

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--port", required=True)
parser.add_argument("--command", required=True)
parser.add_argument("--output", type=Path, required=True)
parser.add_argument("--timeout", type=float, default=15)
args = parser.parse_args()
token = secrets.token_hex(8)
begin = f"MRR_BEGIN_{token}"
end = f"MRR_END_{token}"
command = (f"stty -echo -onlcr; printf '\\n{begin}\\n'; "
           f"( {args.command} ); mrr_rc=$?; "
           f"printf '\\n{end}:%s\\n' \"$mrr_rc\"; stty echo onlcr\r")
data = bytearray()
with serial.Serial(args.port, 115200, timeout=0.2, write_timeout=3) as port:
    # Windows' small default receive queue can drop fast USB CDC bursts.
    if hasattr(port, "set_buffer_size"):
        port.set_buffer_size(rx_size=4 * 1024 * 1024, tx_size=65536)
    port.write(b"\r")
    time.sleep(0.3)
    data.extend(port.read_all())
    port.write(command.encode("ascii"))
    deadline = time.monotonic() + args.timeout
    match = None
    while time.monotonic() < deadline:
        data.extend(port.read(max(1, min(port.in_waiting, 65536))))
        normalized = bytes(data).replace(b"\r\n", b"\n")
        match = re.search(rb"(?:^|\n)" + end.encode() + rb":(\d+)\n", normalized)
        if match:
            break
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.with_suffix(args.output.suffix + ".raw").write_bytes(data)
if not match:
    raise SystemExit("No completion marker; raw serial transcript saved. Command state unknown.")
start = normalized.find(b"\n" + begin.encode() + b"\n")
if start < 0:
    raise SystemExit("Missing start marker; raw serial transcript saved.")
payload = normalized[start + len(begin) + 2:match.start()]
args.output.write_bytes(payload)
print(payload.decode("utf-8", errors="replace"))
sys.exit(int(match[1]))
