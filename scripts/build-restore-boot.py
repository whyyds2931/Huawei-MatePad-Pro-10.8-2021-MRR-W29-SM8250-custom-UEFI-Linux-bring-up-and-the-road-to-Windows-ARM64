"""Build a fastboot-flashable restore boot image for MRR-W29.

Input : the device's own boot image (kernel must match the installed modules)
        plus the existing initramfs tree
Output: an Android boot v2 image whose ramdisk boots into a recovery shell
        instead of the desktop.

The kernel is reused byte-for-byte so that the in-tree f2fs/overlay modules in
the initramfs still match the running kernel. Only the ramdisk is replaced.
"""
import gzip
import os
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC_BOOT = "C:/mrr-backup/partitions/boot.img.gz"
BASE_CPIO = os.path.join(ROOT, ".scratch/initrd.cpio")
NEW_INIT = os.path.join(ROOT, ".scratch/restore-init/init")
E2FSCK = "C:/mrr-backup/tools/_e2fsck"
OUT_DIR = os.path.join(ROOT, "out/restore")


def parse_cpio(buf):
    i = 0
    items = []
    while i < len(buf) - 110:
        if buf[i:i + 6] != b"070701":
            break
        fields = [int(buf[i + 6 + j * 8:i + 6 + (j + 1) * 8], 16) for j in range(13)]
        ino, mode, uid, gid, nlink, mtime, size = fields[0], fields[1], fields[2], fields[3], fields[4], fields[5], fields[6]
        devmajor, devminor, rdevmajor, rdevminor, namesize, check = fields[7], fields[8], fields[9], fields[10], fields[11], fields[12]
        name = buf[i + 110:i + 110 + namesize - 1].decode("utf-8", "surrogateescape")
        hdr = 110 + namesize
        hdr += (4 - hdr % 4) % 4
        data = buf[i + hdr:i + hdr + size]
        items.append({
            "ino": ino, "mode": mode, "uid": uid, "gid": gid, "nlink": nlink,
            "mtime": mtime, "size": size, "devmajor": devmajor, "devminor": devminor,
            "rdevmajor": rdevmajor, "rdevminor": rdevminor, "name": name, "data": data,
        })
        i = i + hdr + size
        i += (4 - i % 4) % 4
    return items


def write_cpio(items, path):
    out = bytearray()
    for it in items:
        name = it["name"].encode("utf-8", "surrogateescape") + b"\x00"
        data = it["data"]
        fields = [it["ino"], it["mode"], it["uid"], it["gid"], it["nlink"], it["mtime"],
                  len(data), it["devmajor"], it["devminor"], it["rdevmajor"],
                  it["rdevminor"], len(name), 0]
        out += b"070701" + b"".join(b"%08X" % (f & 0xFFFFFFFF) for f in fields)
        out += name
        while len(out) % 4:
            out += b"\x00"
        out += data
        while len(out) % 4:
            out += b"\x00"
    # trailer
    name = b"TRAILER!!!\x00"
    fields = [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, len(name), 0]
    out += b"070701" + b"".join(b"%08X" % (f & 0xFFFFFFFF) for f in fields)
    out += name
    while len(out) % 4:
        out += b"\x00"
    open(path, "wb").write(out)
    return len(out)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)

    # ---- 1. rebuild the ramdisk ----
    items = parse_cpio(open(BASE_CPIO, "rb").read())
    by_name = {it["name"]: it for it in items}
    print("base cpio entries:", len(items))

    new_init = open(NEW_INIT, "rb").read()
    if "init" not in by_name:
        sys.exit("base cpio has no /init")
    by_name["init"]["data"] = new_init
    by_name["init"]["size"] = len(new_init)
    by_name["init"]["mode"] = 0o100755

    # static aarch64 e2fsck: the only tool that can repair the pulled ext4 image
    e2 = open(E2FSCK, "rb").read()
    if "bin/e2fsck" in by_name:
        by_name["bin/e2fsck"]["data"] = e2
        by_name["bin/e2fsck"]["size"] = len(e2)
        by_name["bin/e2fsck"]["mode"] = 0o100755
    else:
        items.append({
            "ino": 900001, "mode": 0o100755, "uid": 0, "gid": 0, "nlink": 1,
            "mtime": 1764000000, "size": len(e2), "devmajor": 0, "devminor": 0,
            "rdevmajor": 0, "rdevminor": 0, "name": "bin/e2fsck", "data": e2,
        })

    cpio_path = os.path.join(OUT_DIR, "restore.cpio")
    n = write_cpio(items, cpio_path)
    print("new cpio: %d bytes" % n)

    gz_path = os.path.join(OUT_DIR, "restore-initramfs.img")
    with gzip.open(gz_path, "wb", compresslevel=1) as f:
        f.write(open(cpio_path, "rb").read())
    rd = open(gz_path, "rb").read()
    print("new ramdisk (gzip): %d bytes" % len(rd))

    # ---- 2. reuse the original kernel and boot header ----
    orig = gzip.decompress(open(SRC_BOOT, "rb").read())
    if orig[:8] != b"ANDROID!":
        sys.exit("unexpected boot image magic")
    k_size = struct.unpack_from("<I", orig, 8)[0]
    k_addr = struct.unpack_from("<I", orig, 12)[0]
    r_addr = struct.unpack_from("<I", orig, 20)[0]
    page = struct.unpack_from("<I", orig, 36)[0]
    hdr_ver = struct.unpack_from("<I", orig, 40)[0]
    print("orig kernel=%d page=%d header_version=%d" % (k_size, page, hdr_ver))

    kernel = orig[page:page + k_size]
    header = bytearray(orig[:page])

    struct.pack_into("<I", header, 8, len(kernel))
    struct.pack_into("<I", header, 16, len(rd))
    struct.pack_into("<I", header, 24, 0)   # no second stage
    # keep kernel_addr / ramdisk_addr / tags_addr / page_size / cmdline as-is

    def pad(b, align):
        rem = len(b) % align
        return b if rem == 0 else b + b"\x00" * (align - rem)

    img = bytes(header)
    img += pad(kernel, page)
    img += pad(rd, page)

    part_size = 100663296  # boot partition is 96 MiB
    if len(img) > part_size:
        sys.exit("image %d exceeds partition %d" % (len(img), part_size))
    img += b"\x00" * (part_size - len(img))

    out = os.path.join(OUT_DIR, "restore-boot.img")
    open(out, "wb").write(img)
    print("wrote %s (%d bytes, %.1f MiB used)"
          % (out, len(img), (len(header) + len(pad(kernel, page)) + len(pad(rd, page))) / 1048576))
    return 0


if __name__ == "__main__":
    sys.exit(main())
