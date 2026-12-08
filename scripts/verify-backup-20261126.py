#!/usr/bin/env python3
"""Verify out/backup-20261126/ without touching the device.

Checks, per file:
  * gzip stream is complete (decompress to /dev/null, count bytes)
  * byte count matches the sysfs size recorded at backup time
  * sha256 of the .gz matches manifest.json

Usage: python scripts/verify-backup-20261126.py [--full]
  --full also re-reads the 16 GiB root image (slow, ~2 min on H:)
"""
import gzip
import hashlib
import json
import os
import sys

OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "out", "backup-20261126"))
MP = os.path.join(OUT, "manifest.json")


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def gz_len(path):
    n = 0
    with gzip.open(path, "rb") as g:
        while True:
            b = g.read(8 << 20)
            if not b:
                break
            n += len(b)
    return n


def main():
    full = "--full" in sys.argv
    if not os.path.exists(MP):
        sys.exit("manifest.json missing")
    m = json.load(open(MP))
    bad = 0

    print("%-22s %12s %12s %-8s %s" % ("item", "raw bytes", "gz bytes", "sha256", "result"))
    for label, rec in sorted(m.get("partitions", {}).items()):
        p = os.path.join(OUT, "partitions", label + ".img.gz")
        if "error" in rec:
            print("%-22s %12s %12s %-8s %s" % (label, "-", "-", "-", "FAILED AT BACKUP"))
            bad += 1
            continue
        if not os.path.exists(p):
            print("%-22s %12s %12s %-8s %s" % (label, "-", "-", "-", "MISSING"))
            bad += 1
            continue
        try:
            n = gz_len(p)
        except Exception as e:
            print("%-22s %12s %12s %-8s GZIP BROKEN: %s" % (label, "-", "-", "-", e))
            bad += 1
            continue
        h = sha256_file(p)
        ok = (n == rec["raw_bytes"]) and (h == rec["gz_sha256"])
        print("%-22s %12d %12d %-8s %s" % (label, n, os.path.getsize(p), h[:8],
                                           "OK" if ok else "MISMATCH"))
        bad += 0 if ok else 1

    r = m.get("rootfs")
    if r:
        p = os.path.join(OUT, "rootfs", "arch-root.img.gz")
        if not os.path.exists(p):
            print("%-22s %s" % ("rootfs", "MISSING"))
            bad += 1
        elif full:
            n = gz_len(p)
            h = sha256_file(p)
            ok = n == r["raw_bytes"] and h == r["gz_sha256"]
            print("%-22s %12d %12d %-8s %s" % ("rootfs(arch-root)", n, os.path.getsize(p),
                                               h[:8], "OK" if ok else "MISMATCH"))
            bad += 0 if ok else 1
        else:
            print("%-22s %12s %12d %-8s %s" % ("rootfs(arch-root)", "skipped",
                                               os.path.getsize(p), r["gz_sha256"][:8],
                                               "gz present (use --full)"))

    print("\n%s" % ("ALL OK" if bad == 0 else "%d PROBLEM(S)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
