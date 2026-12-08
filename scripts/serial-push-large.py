#!/usr/bin/env python3
"""Push a large file to the device over the gadget serial, in verified segments.

Why segmented: a single 1.16 GB base64 stream over ~40 minutes has no error
recovery -- one lost byte and the whole transfer restarts.  Each segment is
decoded into its own /run/seg.NNN, SHA-256 checked on the device, and only
then appended to the destination.  A failed segment is re-sent on its own.

Protocol per segment (device is busybox ash):

    MRRX_A=<r1>; MRRX_B=<r2>
    stty -echo -onlcr; base64 -d > /run/seg.NNN; RC=$?; stty echo onlcr
    printf '\\n%s:%s:%s\\n' "$MRRX_A$MRRX_B" "$RC" "$(sha256sum /run/seg.NNN ...)"

The marker is split in two shell variables so the echo of the command line
cannot contain the assembled marker and race the real completion.  Note the
marker has no literal prefix: the printf format starts with the two variable
expansions, so a reader must match a bare 16-hex-char token.
"""
import argparse
import base64
import hashlib
import os
import re
import secrets
import sys
import time

import serial

CHUNK = 32768
LINE = 76


def die(msg):
    print(f"error: {msg}", file=sys.stderr)
    raise SystemExit(1)


def read_until(port, pattern, timeout, label):
    """Read until `pattern` (compiled bytes regex) matches; return the match."""
    deadline = time.monotonic() + timeout
    buf = bytearray()
    while time.monotonic() < deadline:
        chunk = port.read(max(1, min(port.in_waiting or 1, 65536)))
        if chunk:
            buf.extend(chunk)
            m = pattern.search(bytes(buf))
            if m:
                return m
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="COM27")
    ap.add_argument("--source", required=True)
    ap.add_argument("--destination", required=True,
                    help="absolute path on the device, e.g. /run/mrr-arch.img.gz")
    ap.add_argument("--segment", type=int, default=32 * 1024 * 1024)
    ap.add_argument("--retries", type=int, default=3)
    ap.add_argument("--timeout", type=float, default=600)
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--resume", action="store_true",
                    help="keep an existing destination and append")
    ap.add_argument("--offset", type=int, default=0,
                    help="resume at this byte offset; the device file must "
                         "already be exactly this long")
    a = ap.parse_args()

    total = os.path.getsize(a.source)
    if total == 0:
        die("source is empty")
    # /root and /var/tmp are allowed for full-system payloads: the Arch rootfs
    # is large and /run is a tmpfs, so a 2.5 GB archive must land on the disk.
    if not a.destination.startswith(("/run/", "/bin/", "/etc/", "/root/", "/var/tmp/")):
        die("destination must live under /run, /bin, /etc, /root or /var/tmp")

    print(f"source {total} bytes -> {a.destination} "
          f"(segments of {a.segment >> 20} MiB)")

    with serial.Serial(a.port, a.baud, timeout=0.5, write_timeout=300) as port:
        if hasattr(port, "set_buffer_size"):
            port.set_buffer_size(rx_size=4 * 1024 * 1024, tx_size=4 * 1024 * 1024)

        port.write(b"\r")
        time.sleep(0.4)
        port.read_all()

        # Start from a known-empty destination unless resuming.  The cleanup
        # and the acknowledgement are separate commands on purpose: a single
        # long command line wraps at the terminal width and could drop the
        # marker at column 0, where it would look like a real reply.
        if a.offset:
            # Resume path: the device file must already be exactly the prefix
            # we assume.  Appending to a file of a different length would
            # shift every later byte and only surface at the final checksum.
            tag0 = secrets.token_hex(6)
            size_marker = f"MRR_SIZE_{tag0}"
            # The leading \n matters: with `stty -echo` the shell does not echo
            # the command, so the reply lands directly after the prompt
            # ("# MRR_SIZE_ab12:33554432") and a marker anchored to a line start
            # would never match.
            port.write((f"printf '\\n%s:%s\\n' '{size_marker}' "
                        f"\"$(wc -c < {a.destination} 2>/dev/null || echo 0)\"")
                       .encode() + b"\r")
            m0 = read_until(port,
                            re.compile(rb"\n" + re.escape(size_marker.encode()) +
                                       rb":(\d+)"), 60, "size")
            if not m0:
                die("could not read the destination size for resume")
            have = int(m0.group(1))
            if have != a.offset:
                die(f"device holds {have} bytes but --offset says {a.offset}; "
                    f"use --offset {have}, or rerun without --offset")
            print(f"resuming at {have} bytes")
        else:
            port.write(f"rm -f {a.destination} /run/seg.*".encode() + b"\r")
            time.sleep(1.5)
            port.read_all()
        tag = secrets.token_hex(6)
        done_marker = f"MRR_PREP_{tag}".encode()
        # Kept short so it never wraps: onlcr turns the newlines into CRLF.
        port.write(b"printf '\\n" + done_marker + b"\\n'\r")
        if not read_until(port, re.compile(rb"\n" + re.escape(done_marker) + rb"\r?\n"),
                          60, "prep"):
            die("device did not confirm preparation")

        offset = a.offset
        seg_no = a.offset // a.segment
        t_start = time.monotonic()
        with open(a.source, "rb") as src:
            while offset < total:
                want = min(a.segment, total - offset)
                src.seek(offset)
                raw = src.read(want)
                if len(raw) != want:
                    die(f"short read at offset {offset}")
                seg_sha = hashlib.sha256(raw).hexdigest()
                payload = base64.b64encode(raw)

                for attempt in range(1, a.retries + 1):
                    r1, r2 = secrets.token_hex(4), secrets.token_hex(4)
                    dev = f"/run/seg.{seg_no:03d}"
                    port.write(f"MRRX_A={r1}; MRRX_B={r2}\r".encode())
                    time.sleep(0.15)
                    port.read_all()
                    cmd = (
                        "stty -echo -onlcr; "
                        f"base64 -d > {dev}; RC=$?; "
                        "stty echo onlcr; "
                        "printf '\\n%s:%s:%s\\n' \"$MRRX_A$MRRX_B\" \"$RC\" "
                        f"\"$(sha256sum {dev} 2>/dev/null | cut -d' ' -f1)\""
                    )
                    port.write(cmd.encode() + b"\r")
                    time.sleep(0.35)
                    port.read_all()

                    t0 = time.monotonic()
                    for i in range(0, len(payload), CHUNK):
                        piece = payload[i:i + CHUNK]
                        lines = [piece[j:j + LINE]
                                 for j in range(0, len(piece), LINE)]
                        port.write(b"\n".join(lines) + b"\n")
                    port.write(b"\x04")

                    pat = re.compile(rb"\n" + (r1 + r2).encode() +
                                     rb":(\d+):([0-9a-f]{64})")
                    m = read_until(port, pat, a.timeout, f"segment {seg_no}")
                    dt = time.monotonic() - t0
                    if not m:
                        print(f"  seg {seg_no} attempt {attempt}: no reply "
                              f"after {dt:.0f}s")
                        continue
                    rc, dev_sha = int(m.group(1)), m.group(2).decode()
                    if rc != 0 or dev_sha != seg_sha:
                        print(f"  seg {seg_no} attempt {attempt}: rc={rc} "
                              f"sha {'ok' if dev_sha == seg_sha else 'MISMATCH'}")
                        continue

                    # Append and drop the segment, so peak tmpfs use stays
                    # near the final size instead of double it.
                    tag2 = secrets.token_hex(6)
                    ok_marker = f"MRR_APP_{tag2}"
                    app = (f"cat {dev} >> {a.destination} && rm -f {dev} && "
                           f"printf '\\n%s:%s\\n' '{ok_marker}' "
                           f"\"$(wc -c < {a.destination})\"")
                    port.write(app.encode() + b"\r")
                    m2 = read_until(port,
                                    re.compile(rb"\n" + re.escape(ok_marker.encode()) +
                                               rb":(\d+)"), 120, "append")
                    if not m2:
                        die(f"segment {seg_no} was verified but appending failed")
                    grown = int(m2.group(1))
                    expect = offset + want
                    if grown != expect:
                        die(f"destination is {grown} bytes, expected {expect}")
                    break
                else:
                    die(f"segment {seg_no} failed {a.retries} times at offset {offset}")

                offset += want
                seg_no += 1
                el = time.monotonic() - t_start
                moved = offset - a.offset
                rate = moved / el / 1024 if el > 0 else 0
                pct = offset * 100 // total
                print(f"  {pct:3d}%  {offset}/{total}  {rate:5.0f} KiB/s  "
                      f"eta {(total - offset) / max(rate * 1024, 1) / 60:4.1f} min",
                      flush=True)

        # Whole-file verification against the host copy.
        host_sha = hashlib.sha256()
        with open(a.source, "rb") as f:
            for b in iter(lambda: f.read(1 << 20), b""):
                host_sha.update(b)
        expected = host_sha.hexdigest()
        tag3 = secrets.token_hex(6)
        fin = f"MRR_FIN_{tag3}"
        port.write((f"stty echo onlcr; printf '\\n%s:%s\\n' '{fin}' "
                    f"\"$(sha256sum {a.destination} | cut -d' ' -f1)\"").encode() + b"\r")
        m3 = read_until(port, re.compile(rb"\n" + re.escape(fin.encode()) +
                                         rb":([0-9a-f]{64})"), 300, "final")
        el = time.monotonic() - t_start
        if not m3:
            die("no final checksum reply")
        dev = m3.group(1).decode()
        print(f"\ntransferred {total} bytes in {el / 60:.1f} min "
              f"({total / el / 1024:.0f} KiB/s)")
        print(f"host   sha256 {expected}")
        print(f"device sha256 {dev}")
        if dev != expected:
            die("whole-file checksum mismatch")
        print("OK: device copy is byte-identical")


if __name__ == "__main__":
    main()
