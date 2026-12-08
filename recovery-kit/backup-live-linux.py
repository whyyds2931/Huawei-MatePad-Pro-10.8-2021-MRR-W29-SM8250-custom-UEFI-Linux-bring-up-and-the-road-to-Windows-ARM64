#!/usr/bin/env python3
"""Stream an MRR-W29 backup from a running Linux recovery over SSH.

No tablet partition is written. Partition data is compressed on the tablet and
the Linux root image is read by pathname, so the script never needs a full
userdata image on the host.
"""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import time

CRITICAL = (
    "boot", "recovery", "recovery_vbmeta", "vbmeta", "vbmeta_system",
    "vbmeta_vendor", "vbmeta_odm", "vbmeta_cust", "vbmeta_hw_product",
    "dtbo", "preload", "patch", "reserved1", "misc", "persist", "oeminfo",
    "devinfo", "modemst1", "modemst2", "fsg", "fsc",
)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(8 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def run_ssh(ssh, command, check=True):
    return subprocess.run(ssh + [command], check=check, capture_output=True, text=True)


def stream_gzip(ssh, command, target: Path):
    partial = target.with_suffix(target.suffix + ".partial")
    if partial.exists():
        partial.unlink()
    with partial.open("wb") as output:
        process = subprocess.Popen(ssh + [command], stdout=output, stderr=subprocess.PIPE)
        stderr = process.communicate()[1]
    if process.returncode:
        partial.unlink(missing_ok=True)
        raise RuntimeError(stderr.decode("utf-8", "replace")[-1000:])
    partial.replace(target)


def gzip_raw_facts(path: Path):
    raw_hash = hashlib.sha256()
    raw_bytes = 0
    with gzip.open(path, "rb") as stream:
        for chunk in iter(lambda: stream.read(8 << 20), b""):
            raw_hash.update(chunk)
            raw_bytes += len(chunk)
    return raw_bytes, raw_hash.hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="root@192.168.1.173")
    parser.add_argument("--key", default=str(Path.home() / ".ssh/id_ed25519_mrr"))
    parser.add_argument("--output")
    parser.add_argument("--root-image", default="/run/android-data-rw/mrr-linux/arch-root.img")
    parser.add_argument("--with-super", action="store_true")
    args = parser.parse_args()

    destination = args.output or time.strftime("E:/mrr-w29-backup/live-%Y%m%d-%H%M%S")
    output = Path(destination).resolve()
    if output.exists() and any(output.iterdir()):
        raise SystemExit(f"refusing to merge into non-empty backup directory: {output}")
    output.mkdir(parents=True, exist_ok=True)
    (output / "partitions").mkdir(exist_ok=True)
    (output / "rootfs").mkdir(exist_ok=True)
    ssh = ["ssh", "-i", args.key, "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no",
           "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=8", args.host]

    identity = run_ssh(ssh, "cat /proc/device-tree/model 2>/dev/null; tr -d '\\0' </proc/device-tree/compatible 2>/dev/null; uname -a")
    text = identity.stdout
    if "MRR" not in text and "mrr-w29" not in text.lower():
        raise SystemExit("remote machine did not identify as MRR-W29: " + repr(text))

    names = list(CRITICAL) + (["super"] if args.with_super else [])
    manifest = {
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "host": args.host,
        "identity": text,
        "partitions": {},
        "rootfs": {},
    }
    manifest_path = output / "manifest.json"

    for name in names:
        remote = "/dev/disk/by-partlabel/" + name
        probe = run_ssh(ssh, f"test -b {shlex.quote(remote)} && blockdev --getsize64 {shlex.quote(remote)}", check=False)
        if probe.returncode:
            manifest["partitions"][name] = {"error": "partition not present"}
            continue
        expected = int(probe.stdout.strip())
        target = output / "partitions" / (name + ".img.gz")
        stream_gzip(ssh, f"dd if={shlex.quote(remote)} bs=4M status=none | gzip -1", target)
        raw_bytes, raw_sha = gzip_raw_facts(target)
        if raw_bytes != expected:
            raise RuntimeError(f"{name}: raw length {raw_bytes} != {expected}")
        manifest["partitions"][name] = {
            "raw_bytes": raw_bytes,
            "raw_sha256": raw_sha,
            "gzip_bytes": target.stat().st_size,
            "gzip_sha256": sha256_file(target),
        }
        manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    root = shlex.quote(args.root_image)
    root_probe = run_ssh(ssh, f"test -f {root} && stat -c %s {root}", check=False)
    if root_probe.returncode:
        manifest["rootfs"] = {"error": f"root image not found: {args.root_image}"}
    else:
        expected = int(root_probe.stdout.strip())
        target = output / "rootfs/arch-root.img.gz"
        run_ssh(ssh, "sync")
        stream_gzip(ssh, f"gzip -1 < {root}", target)
        raw_bytes, raw_sha = gzip_raw_facts(target)
        if raw_bytes != expected:
            raise RuntimeError(f"rootfs: raw length {raw_bytes} != {expected}")
        manifest["rootfs"] = {
            "source": args.root_image,
            "live_copy": True,
            "e2fsck_required_after_restore": True,
            "raw_bytes": raw_bytes,
            "raw_sha256": raw_sha,
            "gzip_bytes": target.stat().st_size,
            "gzip_sha256": sha256_file(target),
        }
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"BACKUP_COMPLETE {manifest_path}")


if __name__ == "__main__":
    main()

