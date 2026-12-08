#!/usr/bin/env python3
"""Back up the MRR-W29 device partitions and the Arch root image to the host.

Why: the device is about to receive a modified `super` plus `userdata`
format and AVB disable.  That erases /data (which holds
/mrr-linux/arch-root.img) and may overwrite boot/vbmeta.  Everything we
touched in this project has to survive on the host first.

Transport: password-less SSH over WiFi (192.168.1.173).  Each partition is
streamed as `dd | gzip -1` on the device, decompressed never, written to
out/backup-<date>/ and verified with `gzip -t` + byte count.

Usage:
  python scripts/backup-device-20261126.py small     # partitions only
  python scripts/backup-device-20261126.py rootfs    # /dev/loop0 (16 GiB)
  python scripts/backup-device-20261126.py all
"""
import gzip
import hashlib
import json
import os
import subprocess
import sys
import time

DEV = "root@192.168.1.173"
KEY = os.path.expanduser("~/.ssh/id_ed25519_mrr")
OUT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "out", "backup-20261126"))

# label -> why it matters
PARTITIONS = [
    ("boot", "LUN4 Android boot (HarmonyOS chain / our payload history)"),
    ("recovery", "LUN0 96 MiB, holds the Linux boot FIT we flash"),
    ("recovery_vbmeta", "LUN0 1 MiB, AVB descriptor paired with recovery"),
    ("vbmeta", "LUN4 global vbmeta, will be disabled by the new package"),
    ("vbmeta_system", "LUN0 system vbmeta"),
    ("vbmeta_vendor", "LUN0 vendor vbmeta"),
    ("vbmeta_odm", "LUN0 odm vbmeta"),
    ("vbmeta_cust", "LUN0 cust vbmeta"),
    ("vbmeta_hw_product", "LUN0 hw_product vbmeta"),
    ("dtbo", "LUN4 dtbo"),
    ("patch", "LUN0 256 MiB, our ESP + logs"),
    ("reserved1", "LUN0 8 MiB, simpleinit cfg/log"),
    ("misc", "LUN0 2 MiB, Android BCB"),
    ("persist", "LUN0 32 MiB, sensor/calibration data"),
    ("oeminfo", "LUN0 96 MiB, device identity / unlock state"),
    ("devinfo", "LUN4 devinfo"),
    ("modemst1", "LUN4 modem NV"),
    ("modemst2", "LUN4 modem NV"),
    ("fsg", "LUN4 fsg"),
    ("fsc", "LUN4 fsc"),
]

SSH = ["ssh", "-i", KEY, "-o", "StrictHostKeyChecking=no",
       "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=6", DEV]


def run(cmd, timeout=None):
    return subprocess.run(SSH + [cmd], capture_output=True, text=True, timeout=timeout)


def sizes_map():
    """One round-trip: emit label<TAB>bytes for every requested label."""
    labels = " ".join(l for l, _ in PARTITIONS)
    sh = (
        'for n in /dev/disk/by-partlabel/*; do '
        'b=$(basename "$n"); '
        'src=$(readlink -f "$n"); '
        's=$(cat /sys/class/block/$(basename "$src")/size 2>/dev/null || echo 0); '
        'echo "$b $((s*512))"; done'
    )
    r = run(sh)
    out = {}
    for line in r.stdout.splitlines():
        p = line.split()
        if len(p) == 2 and p[1].isdigit():
            out[p[0]] = int(p[1])
    return out


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def stream_to(label, dest, expect):
    """dd | gzip on the device, gzip stream straight into the local file."""
    t0 = time.time()
    cmd = "dd if=/dev/disk/by-partlabel/%s bs=4M 2>/dev/null | gzip -1" % label
    with open(dest, "wb") as f:
        p = subprocess.Popen(SSH + [cmd], stdout=f, stderr=subprocess.PIPE)
        err = p.communicate()[1]
    rc = p.returncode
    dt = time.time() - t0
    if rc != 0:
        raise RuntimeError("ssh/dd failed for %s: %s" % (label, err.decode("utf-8", "replace")[-400:]))
    # verify: gzip integrity + uncompressed length matches sysfs
    n = 0
    with gzip.open(dest, "rb") as g:
        while True:
            b = g.read(8 << 20)
            if not b:
                break
            n += len(b)
    if expect and n != expect:
        raise RuntimeError("%s length mismatch: got %d expected %d" % (label, n, expect))
    return n, dt


def backup_small():
    os.makedirs(os.path.join(OUT, "partitions"), exist_ok=True)
    smap = sizes_map()
    manifest = {}
    mp = os.path.join(OUT, "manifest.json")
    if os.path.exists(mp):
        manifest = json.load(open(mp))
    manifest.setdefault("device", "MRR-W29 192.168.1.173")
    manifest.setdefault("created", time.strftime("%Y-%m-%dT%H:%M:%S%z"))
    manifest.setdefault("partitions", {})

    for label, why in PARTITIONS:
        if label not in smap:
            print("SKIP %-18s not present" % label)
            continue
        expect = smap[label]
        dest = os.path.join(OUT, "partitions", label + ".img.gz")
        print("== %-18s %8.1f MiB  %s" % (label, expect / 1048576, why), flush=True)
        try:
            n, dt = stream_to(label, dest, expect)
        except Exception as e:
            print("   FAIL %s" % e, flush=True)
            manifest["partitions"][label] = {"error": str(e)}
            continue
        h = sha256_file(dest)
        mb = os.path.getsize(dest) / 1048576
        print("   ok raw=%d B gz=%.1f MiB %.1fs (%.1f MiB/s) sha256=%s"
              % (n, mb, dt, (n / 1048576) / max(dt, .001), h[:16]), flush=True)
        manifest["partitions"][label] = {
            "raw_bytes": n, "gz_bytes": os.path.getsize(dest),
            "gz_sha256": h, "seconds": round(dt, 1), "note": why,
        }
        json.dump(manifest, open(mp, "w"), indent=2)

    # GPT backup (both LUN0 and LUN4 style); sgdisk may not exist
    gpt = run("command -v sgdisk >/dev/null && "
              "sgdisk --backup=/tmp/gpt-sda.bin /dev/sda >/dev/null 2>&1 && "
              "sgdisk --backup=/tmp/gpt-sde.bin /dev/sde >/dev/null 2>&1 && echo OK || echo NO")
    if "OK" in gpt.stdout:
        for name in ("gpt-sda.bin", "gpt-sde.bin"):
            dest = os.path.join(OUT, "partitions", name)
            subprocess.run(["scp", "-i", KEY, "-o", "StrictHostKeyChecking=no",
                            "%s:/tmp/%s" % (DEV, name), dest], capture_output=True)
            if os.path.exists(dest):
                print("   gpt %s sha256=%s" % (name, sha256_file(dest)[:16]))
        manifest["gpt"] = {n: sha256_file(os.path.join(OUT, "partitions", n))
                           for n in ("gpt-sda.bin", "gpt-sde.bin")
                           if os.path.exists(os.path.join(OUT, "partitions", n))}
    else:
        # fall back: plain dd of the first 34 sectors + last 33 (GPT layout)
        for dev, name in (("/dev/sda", "gpt-sda-head.bin"),):
            dest = os.path.join(OUT, "partitions", name)
            with open(dest, "wb") as f:
                subprocess.run(SSH + ["dd if=%s bs=512 count=34 2>/dev/null" % dev],
                               stdout=f, stderr=subprocess.DEVNULL)
            manifest.setdefault("gpt", {})[name] = sha256_file(dest)
            print("   gpt fallback %s sha256=%s size=%d" % (name, sha256_file(dest)[:16], os.path.getsize(dest)))

    json.dump(manifest, open(mp, "w"), indent=2)
    print("\nmanifest:", mp)


def backup_rootfs():
    os.makedirs(os.path.join(OUT, "rootfs"), exist_ok=True)
    dest = os.path.join(OUT, "rootfs", "arch-root.img.gz")
    print("== /dev/loop0 -> %s" % dest, flush=True)
    # quiesce writes as much as possible without freezing the FS
    run("sync; sync; echo 3 > /proc/sys/vm/drop_caches")
    t0 = time.time()
    cmd = "dd if=/dev/loop0 bs=8M 2>/tmp/dd-loop0.err | gzip -1"
    with open(dest, "wb") as f:
        p = subprocess.Popen(SSH + [cmd], stdout=f, stderr=subprocess.PIPE)
        err = p.communicate()[1]
    dt = time.time() - t0
    if p.returncode != 0:
        raise SystemExit("ssh/dd failed: %s" % err.decode("utf-8", "replace")[-500:])
    size = os.path.getsize(dest)
    print("   gz=%.2f GiB in %.1fs (%.1f MiB/s)" % (size / 2**30, dt, (size / 1048576) / dt), flush=True)
    print("   verifying gzip stream ...", flush=True)
    n = 0
    with gzip.open(dest, "rb") as g:
        while True:
            b = g.read(16 << 20)
            if not b:
                break
            n += len(b)
    print("   raw=%d B (%.2f GiB)" % (n, n / 2**30))
    mp = os.path.join(OUT, "manifest.json")
    manifest = json.load(open(mp)) if os.path.exists(mp) else {}
    manifest["rootfs"] = {
        "source": "/dev/loop0 <- /mrr-linux/arch-root.img",
        "raw_bytes": n, "gz_bytes": size, "gz_sha256": sha256_file(dest),
        "seconds": round(dt, 1),
        "fsck_required_after_restore": True,
        "note": "read from the live rw-mounted ext4; run e2fsck -fy after restore",
    }
    json.dump(manifest, open(mp, "w"), indent=2)
    print("manifest updated:", mp)


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "small"
    if what in ("small", "all"):
        backup_small()
    if what in ("rootfs", "all"):
        backup_rootfs()
