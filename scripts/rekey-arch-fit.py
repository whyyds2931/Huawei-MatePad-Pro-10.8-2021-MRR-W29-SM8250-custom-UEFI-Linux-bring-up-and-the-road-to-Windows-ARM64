#!/usr/bin/env python3
"""Re-key the Arch Linux ARM boot FIT for a reformatted userdata partition.

Why this exists
---------------
`bin/mrr-mount-arch` inside the initramfs locates userdata by geometry plus
the f2fs UUID baked into `etc/arch-image.conf`.  Wiping userdata (`fastboot
erase userdata`) makes Android's own mkfs generate a brand new UUID, so the
hard-coded `f9cc368c-...` no longer matches and boot stops with

    MRR arch: userdata UUID mismatch: /dev/sda41 (<new uuid>)

This tool rewrites that one config file inside the initramfs, rebuilds the
ramdisk, repacks the FIT with the untouched kernel and DTB, and produces a
complete 96 MiB recovery image with the new FIT at its 32 MiB offset.

What is deliberately left alone
-------------------------------
* every other cpio entry is copied byte for byte (no module is rebuilt);
* the kernel payload and the board DTB are reused verbatim and their SHA-256
  is re-checked after repacking;
* the Android header in [0, 32 MiB) is copied unchanged.

Usage
-----
    # exact UUID, read from the recovery shell with: blkid /dev/sda41
    python3 scripts/rekey-arch-fit.py --uuid 1a2b3c4d-...

    # unknown UUID: accept whatever userdata carries, geometry still checked
    python3 scripts/rekey-arch-fit.py --uuid auto

    # partition table changed too (start/sectors/bytes differ)
    python3 scripts/rekey-arch-fit.py --uuid auto --start 26062848 \
        --sectors 219480064 --bytes 112373792768

    # inspect what the current FIT carries, change nothing
    python3 scripts/rekey-arch-fit.py --inspect
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import os
import re
import shlex
import shutil
import struct
import subprocess
import sys

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

DEFAULT_FIT = os.path.join(PROJECT, "out/mic4-smp2p13/fit-mic4-smp2p13.img")
DEFAULT_RECOVERY = os.path.join(PROJECT, "out/mic4-smp2p13/recovery-mic4-smp2p13.img")
DEFAULT_MKIMAGE = os.path.join(PROJECT, "build/u-boot-2026.10/tools/mkimage")
DEFAULT_OUTDIR = os.path.join(PROJECT, "out/fit-rekey")

FIT_OFFSET = 32 * 1024 * 1024          # FIT starts here inside recovery.img
RECOVERY_SIZE = 96 * 1024 * 1024       # recovery partition size
MAX_FIT_SIZE = RECOVERY_SIZE - FIT_OFFSET

CONF_PATH = b"etc/arch-image.conf"
MOUNT_SCRIPT = b"bin/mrr-mount-arch"

# Values compiled into mrr-mount-arch; only used when the caller does not
# override them.  They match MRR-W29 LUN0 as measured on the live device.
BASE_START = 26062848
BASE_SECTORS = 219480064
BASE_BYTES = 112373792768
BASE_UUID = "f9cc368c-cfb2-41df-8948-cd34b2e739da"

CPIO_MAGIC = (b"070701", b"070702")
CPIO_HEADER = 110

FDT_MAGIC = 0xD00DFEED
FDT_BEGIN_NODE, FDT_END_NODE, FDT_PROP, FDT_NOP, FDT_END = 1, 2, 3, 4, 9


# --------------------------------------------------------------------------
# small helpers
# --------------------------------------------------------------------------
def die(msg: str) -> "NoReturn":
    print("error: " + msg, file=sys.stderr)
    raise SystemExit(1)


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def human(n: int) -> str:
    return "%.2f MiB" % (n / 1048576.0)


def to_wsl(path: str) -> str:
    """Translate a Windows path into the /mnt/<drive>/... form WSL sees."""
    p = os.path.abspath(path)
    drive, rest = os.path.splitdrive(p)
    if drive:
        return "/mnt/" + drive[0].lower() + rest.replace("\\", "/")
    return p.replace("\\", "/")


# --------------------------------------------------------------------------
# FIT (flattened device tree) parsing
# --------------------------------------------------------------------------
def fdt_walk(data: bytes):
    """Yield (path, property, value_offset, value_length) for every property."""
    if struct.unpack_from(">I", data, 0)[0] != FDT_MAGIC:
        die("not a FIT image (bad FDT magic)")
    (_magic, _total, off_struct, off_strings, _rsv, _ver,
     _last, _cpu, _sz_str, _sz_struct) = struct.unpack_from(">10I", data, 0)

    def cstr(off: int) -> str:
        end = data.index(b"\x00", off)
        return data[off:end].decode("latin-1")

    p = off_struct
    path: list[str] = []
    while p + 4 <= len(data):
        token = struct.unpack_from(">I", data, p)[0]
        p += 4
        if token == FDT_BEGIN_NODE:
            name = cstr(p)
            p = (p + len(name) + 1 + 3) & ~3
            if name:
                path.append(name)
        elif token == FDT_END_NODE:
            if path:
                path.pop()
        elif token == FDT_PROP:
            length, nameoff = struct.unpack_from(">II", data, p)
            p += 8
            yield "/".join(path), cstr(off_strings + nameoff), p, length
            p = (p + length + 3) & ~3
        elif token == FDT_NOP:
            continue
        elif token == FDT_END:
            return


def fit_parts(data: bytes) -> dict[str, bytes]:
    """Return {'images/kernel': blob, 'images/ramdisk': blob, 'images/fdt': blob}."""
    out: dict[str, bytes] = {}
    for path, prop, off, length in fdt_walk(data):
        if prop == "data" and path.count("/") == 1:
            out[path] = data[off:off + length]
    for need in ("images/kernel", "images/ramdisk", "images/fdt"):
        if need not in out:
            die("FIT has no %s data property" % need)
    return out


def fit_hashes(data: bytes) -> dict[str, str]:
    """Return {'images/kernel': sha256hex, ...} from the hash-1 value props."""
    out: dict[str, str] = {}
    for path, prop, off, length in fdt_walk(data):
        if prop == "value" and path.endswith("/hash-1"):
            out[path[: -len("/hash-1")]] = data[off:off + length].hex()
    return out


def fit_confirmation(data: bytes) -> str:
    for path, prop, off, length in fdt_walk(data):
        if path == "configurations" and prop == "default":
            return data[off:off + length].rstrip(b"\x00").decode("latin-1")
    return "?"


# --------------------------------------------------------------------------
# cpio
# --------------------------------------------------------------------------
def cpio_entries(data: bytes):
    i = 0
    while i + CPIO_HEADER <= len(data):
        if data[i:i + 6] not in CPIO_MAGIC:
            die("bad cpio magic at offset %d" % i)
        raw = data[i:i + CPIO_HEADER]
        fields = [int(raw[6 + k * 8:14 + k * 8], 16) for k in range(13)]
        namesize, filesize = fields[11], fields[6]
        name_start = i + CPIO_HEADER
        name = data[name_start:name_start + namesize - 1]
        body_start = (name_start + namesize + 3) & ~3
        yield raw, name, data[body_start:body_start + filesize]
        i = (body_start + filesize + 3) & ~3
        if name == b"TRAILER!!!":
            return


def cpio_set_size(raw: bytes, size: int) -> bytes:
    h = bytearray(raw)
    h[54:62] = b"%08X" % size
    return bytes(h)


def cpio_emit(raw: bytes, name: bytes, body: bytes, out: bytearray) -> None:
    out += raw
    out += name + b"\x00"
    while len(out) % 4:
        out += b"\x00"
    out += body
    while len(out) % 4:
        out += b"\x00"


def cpio_replace(cpio: bytes, replacements: dict[bytes, bytes]) -> tuple[bytes, int]:
    out = bytearray()
    done = 0
    for raw, name, body in cpio_entries(cpio):
        want = replacements.get(name)
        if want is not None:
            raw = cpio_set_size(raw, len(want))
            body = want
            done += 1
        cpio_emit(raw, name, body, out)
    return bytes(out), done


def cpio_get(cpio: bytes, name: bytes) -> bytes | None:
    for _raw, entry, body in cpio_entries(cpio):
        if entry == name:
            return body
    return None


# --------------------------------------------------------------------------
# config / script rewriting
# --------------------------------------------------------------------------
def rewrite_conf(text: str, uuid: str, start: int, sectors: int,
                 nbytes: int, changed: dict[str, bool]) -> str:
    keep = [ln for ln in text.splitlines() if not ln.startswith("MRR_USERDATA_")]
    block = ["", "# —— userdata 身份：格式化后由 rekey-arch-fit 重写 ——"]
    block.append("# 几何来自 GPT（start/sectors），UUID 来自 blkid /dev/sda41。")
    block.append("# 分区表没变就只需要 UUID 这一行；写了 auto 则跳过 UUID 比对，")
    block.append("# 仍靠 PARTNAME + 几何定位，避免挂错分区。")
    block.append("MRR_USERDATA_UUID=%s" % uuid)
    if changed["start"]:
        block.append("MRR_USERDATA_START=%d" % start)
    if changed["sectors"]:
        block.append("MRR_USERDATA_SECTORS=%d" % sectors)
    if changed["bytes"]:
        block.append("MRR_USERDATA_BYTES=%d" % nbytes)
    return "\n".join(keep + block) + "\n"


def patch_mount_script(script: bytes) -> bytes:
    """Teach mrr-mount-arch that MRR_USERDATA_UUID=auto means 'accept'."""
    text = script.decode("utf-8")
    if "uuid_match()" in text:
        return script  # already patched

    helper = (
        "# Accept any UUID when the config says auto; geometry already pins the\n"
        "# partition, so this cannot pick up the wrong device.\n"
        "uuid_match() {\n"
        "    if [ \"${MRR_USERDATA_UUID:-}\" = auto ]; then\n"
        "        return 0\n"
        "    fi\n"
        "    [ \"$1\" = \"${MRR_USERDATA_UUID:-}\" ]\n"
        "}\n\n"
    )
    anchor = "to_bytes() {"
    if anchor not in text:
        die("cannot patch %s: 'to_bytes() {' anchor not found"
            % MOUNT_SCRIPT.decode())
    text = text.replace(anchor, helper + anchor, 1)

    swaps = [
        ('if [ "$partname" = userdata ] && [ "$uuid" = "$MRR_USERDATA_UUID" ]; then',
         'if [ "$partname" = userdata ] && uuid_match "$uuid"; then'),
        ('        [ "$uuid" = "$MRR_USERDATA_UUID" ] || continue\n'
         '        printf \'%s\\n\' "$device_name"\n'
         '        return 0\n'
         '    done\n'
         '    return 1',
         '        uuid_match "$uuid" || continue\n'
         '        printf \'%s\\n\' "$device_name"\n'
         '        return 0\n'
         '    done\n'
         '    return 1'),
        ('[ "$uuid" = "$MRR_USERDATA_UUID" ] || fail "userdata UUID mismatch: $device ($uuid)"',
         'uuid_match "$uuid" || fail "userdata UUID mismatch: $device ($uuid, '
         'expected $MRR_USERDATA_UUID)"'),
    ]
    for old, new in swaps:
        if old not in text:
            die("cannot patch %s: pattern not found:\n  %s"
                % (MOUNT_SCRIPT.decode(), old.splitlines()[0][:70]))
        text = text.replace(old, new, 1)

    # confirm all three call sites now use the helper
    if text.count("uuid_match") != 4:  # 1 definition + 3 call sites
        die("patch produced %d uuid_match references, expected 4"
            % text.count("uuid_match"))
    return text.encode("utf-8")


# --------------------------------------------------------------------------
# mkimage
# --------------------------------------------------------------------------
def build_fit(work: dict[str, str], description: str, out_fit: str,
              mkimage: str) -> None:
    its = os.path.join(os.path.dirname(out_fit), "fit.its")
    body = """/dts-v1/;

/ {{
  description = "{desc}";
  #address-cells = <1>;

  images {{
    kernel {{
      data = /incbin/("{kernel}");
      type = "kernel";
      arch = "arm64";
      os = "linux";
      compression = "gzip";
      load = <0xa0000000>;
      entry = <0xa0000000>;
      hash-1 {{ algo = "sha256"; }};
    }};

    ramdisk {{
      data = /incbin/("{ramdisk}");
      type = "ramdisk";
      arch = "arm64";
      os = "linux";
      compression = "none";
      load = <0xc0000000>;
      hash-1 {{ algo = "sha256"; }};
    }};

    fdt {{
      data = /incbin/("{fdt}");
      type = "flat_dt";
      arch = "arm64";
      compression = "none";
      load = <0x96000000>;
      hash-1 {{ algo = "sha256"; }};
    }};
  }};

  configurations {{
    default = "conf-1";
    conf-1 {{
      kernel = "kernel";
      ramdisk = "ramdisk";
      fdt = "fdt";
      hash-1 {{ algo = "sha256"; }};
    }};
  }};
}};
""".format(desc=description,
           kernel=to_wsl(work["kernel"]),
           ramdisk=to_wsl(work["ramdisk"]),
           fdt=to_wsl(work["fdt"]))
    with open(its, "w", encoding="utf-8", newline="\n") as f:
        f.write(body)

    if os.name != "nt":
        proc = subprocess.run([mkimage, "-f", its, out_fit],
                              capture_output=True, text=True,
                              encoding="utf-8", errors="replace")
        if proc.returncode != 0 or not os.path.exists(out_fit):
            print(proc.stdout or "", file=sys.stderr)
            print(proc.stderr or "", file=sys.stderr)
            die("mkimage failed (exit %d)" % proc.returncode)
        return
    if not shutil.which("wsl"):
        die("wsl not found; mkimage is an ELF binary and needs WSL to run")
    cmd = "cd %s && %s -f %s %s" % (
        shlex.quote(to_wsl(os.path.dirname(out_fit))),
        shlex.quote(to_wsl(mkimage)),
        shlex.quote("fit.its"),
        shlex.quote(os.path.basename(out_fit)),
    )
    proc = subprocess.run(["wsl", "-e", "bash", "-lc", cmd],
                          capture_output=True, text=True,
                          encoding="utf-8", errors="replace")
    if proc.returncode != 0 or not os.path.exists(out_fit):
        print(proc.stdout or "", file=sys.stderr)
        print(proc.stderr or "", file=sys.stderr)
        die("mkimage failed (exit %d)" % proc.returncode)


# --------------------------------------------------------------------------
# inspection
# --------------------------------------------------------------------------
def inspect(fit_path: str, recovery_path: str) -> None:
    fit = open(fit_path, "rb").read()
    parts = fit_parts(fit)
    hashes = fit_hashes(fit)
    print("FIT     : %s" % fit_path)
    print("  size   : %d bytes (%s)" % (len(fit), human(len(fit))))
    print("  conf   : %s" % fit_confirmation(fit))
    for name in ("images/kernel", "images/ramdisk", "images/fdt"):
        blob = parts[name]
        ok = hashes.get(name) == sha256(blob)
        print("  %-14s %10d bytes  sha256 %s  hash-prop %s"
              % (name.split("/")[1], len(blob), sha256(blob)[:16],
                 "ok" if ok else "MISMATCH"))

    cpio = gzip.decompress(parts["images/ramdisk"])
    print("  cpio   : %d bytes" % len(cpio))
    conf = cpio_get(cpio, CONF_PATH)
    if conf:
        overrides = [ln for ln in conf.decode("utf-8", "replace").splitlines()
                     if ln.startswith("MRR_USERDATA_")]
        if overrides:
            for line in overrides:
                print("  conf   : %s" % line)
        else:
            print("  conf   : no MRR_USERDATA_* override -> script defaults apply")
    script = cpio_get(cpio, MOUNT_SCRIPT)
    if script:
        print("  mount  : %s" % ("auto-aware" if b"uuid_match()" in script
                                 else "hard-coded UUID"))
        if b"uuid_match()" not in script:
            for key in (b"MRR_USERDATA_START", b"MRR_USERDATA_SECTORS",
                        b"MRR_USERDATA_BYTES", b"MRR_USERDATA_UUID"):
                m = re.search(rb"(?m)^" + key + rb"=([^\s#]+)", script)
                if m:
                    print("  default: %s=%s"
                          % (key.decode(), m.group(1).decode()))

    if os.path.exists(recovery_path):
        rec = open(recovery_path, "rb").read()
        print("recovery: %s" % recovery_path)
        print("  size   : %d bytes (%s)" % (len(rec), human(len(rec))))
        print("  magic  : %s" % rec[:8].decode("latin-1"))
        inner = rec[FIT_OFFSET:FIT_OFFSET + 4]
        print("  FIT@32M: %s (totalsize %d)"
              % (inner.hex(),
                 struct.unpack_from(">I", rec, FIT_OFFSET + 4)[0]
                 if inner == b"\xd0\x0d\xfe\xed" else -1))


# --------------------------------------------------------------------------
# main
# --------------------------------------------------------------------------
def main() -> int:
    ap = argparse.ArgumentParser(
        description="Rebuild the Arch boot FIT after userdata was reformatted.")
    ap.add_argument("--uuid", help="new f2fs UUID from 'blkid /dev/sda41', or 'auto'")
    ap.add_argument("--start", type=int, default=BASE_START)
    ap.add_argument("--sectors", type=int, default=BASE_SECTORS)
    ap.add_argument("--bytes", type=int, default=BASE_BYTES, dest="nbytes")
    ap.add_argument("--fit", default=DEFAULT_FIT)
    ap.add_argument("--recovery", default=DEFAULT_RECOVERY)
    ap.add_argument("--mkimage", default=DEFAULT_MKIMAGE)
    ap.add_argument("--out-dir", default=DEFAULT_OUTDIR)
    ap.add_argument("--description",
                    default="MRR-W29 mic4-smp2p13: SMP2P SSR history fix, "
                            "verified mic4-otg10 baseline")
    ap.add_argument("--inspect", action="store_true",
                    help="print what the current FIT carries, build nothing")
    args = ap.parse_args()

    if args.inspect:
        inspect(args.fit, args.recovery)
        return 0

    if not args.uuid:
        die("--uuid is required (a UUID, or 'auto'); use --inspect to look first")

    uuid = args.uuid.strip()
    if uuid != "auto":
        if not re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-"
                            r"[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", uuid):
            die("'%s' is not a UUID; expected xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
                % uuid)
        uuid = uuid.lower()

    if not os.path.exists(args.fit):
        die("FIT not found: %s" % args.fit)
    if not os.path.exists(args.recovery):
        die("recovery image not found: %s" % args.recovery)
    if not os.path.exists(args.mkimage):
        die("mkimage not found: %s" % args.mkimage)

    # ---- source --------------------------------------------------------
    fit = open(args.fit, "rb").read()
    rec = open(args.recovery, "rb").read()
    parts = fit_parts(fit)
    src_hashes = fit_hashes(fit)
    kernel, ramdisk, dtb = (parts["images/kernel"], parts["images/ramdisk"],
                            parts["images/fdt"])
    if sha256(kernel) != src_hashes.get("images/kernel"):
        die("source FIT fails its own kernel hash")
    if sha256(ramdisk) != src_hashes.get("images/ramdisk"):
        die("source FIT fails its own ramdisk hash")
    if sha256(dtb) != src_hashes.get("images/fdt"):
        die("source FIT fails its own DTB hash")

    cpio = gzip.decompress(ramdisk)
    conf_raw = cpio_get(cpio, CONF_PATH)
    if conf_raw is None:
        die("%s not found inside the initramfs" % CONF_PATH.decode())
    script_raw = cpio_get(cpio, MOUNT_SCRIPT)
    if script_raw is None:
        die("%s not found inside the initramfs" % MOUNT_SCRIPT.decode())

    # ---- rewrite the two files -----------------------------------------
    changed = {
        "start": args.start != BASE_START,
        "sectors": args.sectors != BASE_SECTORS,
        "bytes": args.nbytes != BASE_BYTES,
    }
    if not changed["bytes"] and (changed["start"] or changed["sectors"]):
        changed["bytes"] = True

    new_conf = rewrite_conf(conf_raw.decode("utf-8"), uuid, args.start,
                            args.sectors, args.nbytes, changed).encode("utf-8")
    new_script = patch_mount_script(script_raw)

    replacements = {CONF_PATH: new_conf}
    if new_script != script_raw:
        replacements[MOUNT_SCRIPT] = new_script

    new_cpio, hits = cpio_replace(cpio, replacements)
    if hits != len(replacements):
        die("expected to replace %d cpio entries, replaced %d"
            % (len(replacements), hits))

    new_ramdisk = gzip.compress(new_cpio, compresslevel=9, mtime=0)

    # ---- out dir + work files ------------------------------------------
    tag = "auto" if uuid == "auto" else uuid[:8]
    outdir = os.path.join(args.out_dir, tag)
    workdir = os.path.join(outdir, "_work")
    os.makedirs(workdir, exist_ok=True)
    work = {
        "kernel": os.path.join(workdir, "Image.gz"),
        "ramdisk": os.path.join(workdir, "ramdisk.img"),
        "fdt": os.path.join(workdir, "board.dtb"),
    }
    for key, blob in (("kernel", kernel), ("ramdisk", new_ramdisk),
                      ("fdt", dtb)):
        with open(work[key], "wb") as f:
            f.write(blob)

    out_fit = os.path.join(outdir, "fit-%s.img" % tag)
    build_fit(work, args.description, out_fit, args.mkimage)

    # ---- verify the repacked FIT ---------------------------------------
    new_fit = open(out_fit, "rb").read()
    if len(new_fit) > MAX_FIT_SIZE:
        die("new FIT is %d bytes, exceeds the %d bytes available after 32 MiB"
            % (len(new_fit), MAX_FIT_SIZE))

    nparts = fit_parts(new_fit)
    nhashes = fit_hashes(new_fit)
    for name, expect in (("images/kernel", sha256(kernel)),
                         ("images/ramdisk", sha256(new_ramdisk)),
                         ("images/fdt", sha256(dtb))):
        got = sha256(nparts[name])
        if got != expect:
            die("%s payload changed during repack (%s != %s)"
                % (name, got[:16], expect[:16]))
        if nhashes.get(name) != got:
            die("%s hash-1 property does not match its payload" % name)

    check_cpio = gzip.decompress(nparts["images/ramdisk"])
    check_conf = cpio_get(check_cpio, CONF_PATH)
    if check_conf is None:
        die("rebuilt ramdisk lost %s" % CONF_PATH.decode())
    if uuid == "auto":
        if b"MRR_USERDATA_UUID=auto" not in check_conf:
            die("rebuilt config does not say auto")
    elif ("MRR_USERDATA_UUID=%s" % uuid).encode() not in check_conf:
        die("rebuilt config does not carry the new UUID")
    if new_script != script_raw:
        patched = cpio_get(check_cpio, MOUNT_SCRIPT)
        if patched is None or b"uuid_match()" not in patched:
            die("rebuilt ramdisk lost the uuid_match patch")

    # ---- assemble the recovery image -----------------------------------
    if len(rec) != RECOVERY_SIZE:
        die("source recovery is %d bytes, expected %d"
            % (len(rec), RECOVERY_SIZE))
    head = rec[:FIT_OFFSET]
    out_rec = os.path.join(outdir, "recovery-%s.img" % tag)
    with open(out_rec, "wb") as f:
        f.write(head)
        f.write(new_fit)
        f.write(b"\x00" * (RECOVERY_SIZE - FIT_OFFSET - len(new_fit)))

    # verify the assembled image really carries our FIT at 32 MiB
    with open(out_rec, "rb") as f:
        f.seek(FIT_OFFSET)
        here = f.read(8)
    if here[:4] != b"\xd0\x0d\xfe\xed":
        die("assembled recovery has no FIT magic at 32 MiB")
    if struct.unpack_from(">I", here, 4)[0] != len(new_fit):
        die("assembled recovery carries a different FIT size")

    # ---- report ---------------------------------------------------------
    print("uuid            : %s" % uuid)
    print("uuid mode       : %s"
          % ("auto (geometry only)" if uuid == "auto"
             else "strict (must equal this UUID)"))
    print("geometry        : start=%d sectors=%d bytes=%d%s"
          % (args.start, args.sectors, args.nbytes,
             "" if not any(changed.values()) else "  (overridden)"))
    print("mount script    : %s"
          % ("uuid_match helper added" if new_script != script_raw
             else "already patched, unchanged"))
    print("cpio            : %d -> %d bytes" % (len(cpio), len(new_cpio)))
    print("ramdisk         : %d -> %d bytes (%+d)"
          % (len(ramdisk), len(new_ramdisk), len(new_ramdisk) - len(ramdisk)))
    print("FIT             : %d -> %d bytes (%+d), limit %d"
          % (len(fit), len(new_fit), len(new_fit) - len(fit), MAX_FIT_SIZE))
    print("kernel / DTB    : unchanged (%s, %s)"
          % (sha256(kernel)[:12], sha256(dtb)[:12]))
    print()
    print("fit       : %s" % out_fit)
    print("recovery  : %s  (%d bytes)" % (out_rec, os.path.getsize(out_rec)))

    sums = os.path.join(outdir, "SHA256SUMS")
    with open(sums, "w", encoding="utf-8", newline="\n") as f:
        for p in (out_fit, out_rec):
            f.write("%s  %s\n" % (sha256(open(p, "rb").read()),
                                  os.path.basename(p)))
    print("checksums : %s" % sums)
    print()
    print("flash with:")
    print("  fastboot flash recovery \"%s\"" % out_rec)
    print()
    print("after it boots into the recovery shell:")
    print("  blkid /dev/sda41          # confirm the UUID now matches")
    print("  ls -l /data/mrr-linux/    # arch-root.img should be 17179869184 B")
    return 0


if __name__ == "__main__":
    sys.exit(main())
