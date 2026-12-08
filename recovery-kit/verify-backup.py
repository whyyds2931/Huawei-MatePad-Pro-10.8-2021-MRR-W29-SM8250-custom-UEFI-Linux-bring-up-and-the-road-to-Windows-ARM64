#!/usr/bin/env python3
"""Re-verify a backup-live-linux.py output without touching the tablet."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path


def file_sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(8 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def gzip_facts(path):
    digest = hashlib.sha256()
    size = 0
    with gzip.open(path, "rb") as stream:
        for chunk in iter(lambda: stream.read(8 << 20), b""):
            digest.update(chunk)
            size += len(chunk)
    return size, digest.hexdigest()


def check(path, record):
    if not path.is_file():
        return False, "missing"
    if file_sha(path) != record["gzip_sha256"]:
        return False, "compressed SHA256 mismatch"
    size, digest = gzip_facts(path)
    if size != record["raw_bytes"]:
        return False, "raw size mismatch"
    if digest != record["raw_sha256"]:
        return False, "raw SHA256 mismatch"
    return True, "OK"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("backup", type=Path)
    args = parser.parse_args()
    root = args.backup.resolve()
    manifest = json.loads((root / "manifest.json").read_text(encoding="utf-8"))
    failures = 0
    for name, record in sorted(manifest.get("partitions", {}).items()):
        if "error" in record:
            print(f"FAIL partition/{name}: {record['error']}")
            failures += 1
            continue
        ok, reason = check(root / "partitions" / f"{name}.img.gz", record)
        print(("PASS" if ok else "FAIL") + f" partition/{name}: {reason}")
        failures += not ok
    record = manifest.get("rootfs", {})
    if "raw_sha256" in record:
        ok, reason = check(root / "rootfs/arch-root.img.gz", record)
        print(("PASS" if ok else "FAIL") + f" rootfs: {reason}")
        failures += not ok
    else:
        print("FAIL rootfs: " + record.get("error", "missing manifest record"))
        failures += 1
    if failures:
        raise SystemExit(f"BACKUP_VERIFY_FAILED count={failures}")
    print("BACKUP_VERIFY_PASS")


if __name__ == "__main__":
    main()
