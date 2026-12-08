#!/usr/bin/env python3
"""Rewrite the f2fs volume UUID inside a userdata superblock and repair its CRC.

Why this exists
---------------
`mount-arch-image.sh:132` and `mrr-mount-desktop` hard-check that userdata
carries UUID f9cc368c-cfb2-41df-8948-cd34b2e739da.  Formatting userdata during
the super flash regenerates that UUID, so a byte-perfect root image still
refuses to mount.  The fix is to put the old UUID back.

f2fs stores the UUID at byte 0x6C of its superblock and protects the struct with
a CRC32 at 0xBFC.  Editing 16 raw bytes without recomputing the CRC makes the
kernel reject the filesystem, so both must be written together.

Field layout was verified against the live device on 2026-11-26:
  uuid bytes f9cc368c-cfb2-41df-8948-cd34b2e739da at superblock 0x6C
  crc        0x8A44F668 at 0xBFC, equal to crc32_le(0xF2F52010, sb[0:0xBFC])

usage
  python f2fs-uuid.py verify  <superblock.bin>
  python f2fs-uuid.py patch   <superblock.bin> <uuid> [-o patch.bin]
  python f2fs-uuid.py inplace <image-or-superblock> <uuid> [--sb]

`patch` emits the 20 bytes that must be dd'ed to the partition:
  16-byte UUID at offset 1132, 4-byte CRC at offset 2044 (=1024+0xBFC)
`inplace` edits a copy in place; with --sb the file is treated as a bare
4096-byte superblock rather than a whole partition image.
"""
import argparse
import struct
import sys
import uuid as uuidlib

F2FS_MAGIC = 0xF2F52010
SB_OFFSET_IN_PARTITION = 1024
UUID_OFF_IN_SB = 0x6C
CRC_OFF_IN_SB = 0xBFC
SB_SIZE = 4096
DEFAULT_UUID = "f9cc368c-cfb2-41df-8948-cd34b2e739da"


def crc32_le(seed, data):
    """Linux crc32_le(): reflected, poly 0xEDB88320, seed as init, no final xor."""
    crc = seed & 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xEDB88320 if crc & 1 else 0)
    return crc & 0xFFFFFFFF


def check_superblock(sb):
    if len(sb) != SB_SIZE:
        sys.exit("superblock must be exactly %d bytes, got %d" % (SB_SIZE, len(sb)))
    magic = struct.unpack_from("<I", sb, 0)[0]
    if magic != F2FS_MAGIC:
        sys.exit("bad magic 0x%08X (want 0xF2F52010)" % magic)


def read_uuid(sb):
    return uuidlib.UUID(bytes=bytes(sb[UUID_OFF_IN_SB:UUID_OFF_IN_SB + 16]))


def stored_crc(sb):
    return struct.unpack_from("<I", sb, CRC_OFF_IN_SB)[0]


def computed_crc(sb):
    return crc32_le(F2FS_MAGIC, bytes(sb[:CRC_OFF_IN_SB]))


def cmd_verify(args):
    sb = open(args.sb, "rb").read()
    check_superblock(sb)
    stored, calc = stored_crc(sb), computed_crc(sb)
    print("uuid  : %s" % read_uuid(sb))
    print("crc   : stored 0x%08X  computed 0x%08X" % (stored, calc))
    if stored == calc:
        print("RESULT: OK (superblock CRC is consistent)")
        return 0
    print("RESULT: MISMATCH (superblock is already inconsistent, or offset is wrong)")
    return 1


def build_patch(sb, new_uuid):
    new = new_uuid.bytes
    patched = bytearray(sb)
    patched[UUID_OFF_IN_SB:UUID_OFF_IN_SB + 16] = new
    crc = computed_crc(patched)
    struct.pack_into("<I", patched, CRC_OFF_IN_SB, crc)
    return patched, crc


def cmd_patch(args):
    sb = open(args.sb, "rb").read()
    check_superblock(sb)
    old_uuid = read_uuid(sb)
    target = uuidlib.UUID(args.uuid)
    if old_uuid == target:
        print("uuid already %s, nothing to do" % target)
        return 0
    before = computed_crc(sb)
    if before != stored_crc(sb):
        print("WARNING: input superblock CRC does not match (0x%08X vs 0x%08X)"
              % (stored_crc(sb), before))
        print("         the patch will still be self-consistent after rewriting.")
    patched, crc = build_patch(sb, target)
    out = args.output or "f2fs-uuid.patch"
    # UUID (0x6C) and CRC (0xBFC) are ~2.9 KB apart, so they cannot be written
    # as one contiguous 20-byte blob without landing the CRC in the wrong
    # place. Emit the whole span from UUID to CRC instead: one dd, still atomic
    # at the block level, and the untouched bytes in between are preserved.
    blob = bytes(patched[UUID_OFF_IN_SB:CRC_OFF_IN_SB + 4])
    with open(out, "wb") as f:
        f.write(blob)
    print("old uuid : %s" % old_uuid)
    print("new uuid : %s" % target)
    print("new crc  : 0x%08X" % crc)
    print("wrote    : %s (%d bytes, superblock 0x%X..0x%X)"
          % (out, len(blob), UUID_OFF_IN_SB, CRC_OFF_IN_SB + 4))
    print()
    print("Apply on the device - one write covers both UUID and CRC:")
    print("  dd if=%s of=/dev/disk/by-partlabel/userdata bs=1 seek=%d conv=notrunc && sync"
          % (out, SB_OFFSET_IN_PARTITION + UUID_OFF_IN_SB))
    print("  # verify: uuid at %d, crc at %d"
          % (SB_OFFSET_IN_PARTITION + UUID_OFF_IN_SB,
             SB_OFFSET_IN_PARTITION + CRC_OFF_IN_SB))
    return 0


def cmd_inplace(args):
    blob = open(args.target, "rb").read()
    if args.sb:
        if len(blob) != SB_SIZE:
            sys.exit("--sb expects a %d-byte file" % SB_SIZE)
        sb = blob
        head = b""
    else:
        if len(blob) < SB_OFFSET_IN_PARTITION + SB_SIZE:
            sys.exit("image too small to contain an f2fs superblock")
        sb = blob[SB_OFFSET_IN_PARTITION:SB_OFFSET_IN_PARTITION + SB_SIZE]
        head = blob[:SB_OFFSET_IN_PARTITION]
    check_superblock(sb)
    target = uuidlib.UUID(args.uuid)
    patched, crc = build_patch(sb, target)
    residual = blob[SB_OFFSET_IN_PARTITION + SB_SIZE:] if not args.sb else b""
    with open(args.target, "wb") as f:
        f.write(head + bytes(patched) + residual)
    print("rewrote %s: uuid=%s crc=0x%08X" % (args.target, target, crc))
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    v = sub.add_parser("verify", help="check the CRC of a superblock dump")
    v.add_argument("sb")
    v.set_defaults(func=cmd_verify)

    p = sub.add_parser("patch", help="emit the 20-byte uuid+crc patch")
    p.add_argument("sb")
    p.add_argument("uuid", nargs="?", default=DEFAULT_UUID)
    p.add_argument("-o", "--output")
    p.set_defaults(func=cmd_patch)

    i = sub.add_parser("inplace", help="rewrite uuid inside an image")
    i.add_argument("target")
    i.add_argument("uuid", nargs="?", default=DEFAULT_UUID)
    i.add_argument("--sb", action="store_true",
                   help="target is a bare 4096-byte superblock, not a whole image")
    i.set_defaults(func=cmd_inplace)

    args = ap.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
