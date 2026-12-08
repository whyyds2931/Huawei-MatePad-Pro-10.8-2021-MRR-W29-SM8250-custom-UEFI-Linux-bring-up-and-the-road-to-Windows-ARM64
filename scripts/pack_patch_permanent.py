#!/usr/bin/env python3
"""Offline permanent patch layout v3 (AutoReturnDxe removed). No device access.

Layout (patch partition, 256 MiB, unchanged total size):
  0 .. 160 MiB   FAT32 ESP; carries linux/, simpleinit.uefi.conf and the
                 complete 96 MiB stock HarmonyOS boot image as /stockboot.img.
  192 MiB        framebuffer dump region (reserved, offset unchanged from v2)
  208 MiB        diagnostic region (reserved, offset unchanged from v2)

Unlike layout v2 there is no raw stock copy behind a 64 MiB marker: with
AutoReturnDxe gone nothing reads it, and SimpleInit chainloads HarmonyOS from
the ESP file instead of the boot partition. Validate before replacing output.
"""
import hashlib
import json
import shutil
import struct
import sys
import tempfile
from pathlib import Path

MIB = 1024 * 1024
ESP_BYTES = 160 * MIB
FB_OFFSET = 192 * MIB
DIAG_OFFSET = 208 * MIB
PATCH_BYTES = 256 * MIB
STOCK_BYTES = 96 * MIB
STOCK_NAME = "stockboot.img"


def validate_stock(path):
    if path.stat().st_size != STOCK_BYTES:
        raise ValueError("stock boot must be the complete 96 MiB partition readback")
    with path.open("rb") as stream:
        if stream.read(8) != b"ANDROID!":
            raise ValueError("stock boot has no Android boot header")
        stream.seek(-64, 2)
        magic, major, minor, original, offset, size = struct.unpack(
            ">4sIIQQQ", stream.read(36))
        if magic != b"AVBf" or major != 1:
            raise ValueError("missing or unsupported AVB footer in full stock boot")
        if not (0 < original <= offset and size > 0 and offset + size <= STOCK_BYTES - 64):
            raise ValueError("AVB footer points outside the stock boot image")
        stream.seek(offset)
        if stream.read(4) != b"AVB0":
            raise ValueError("AVB footer does not point to vbmeta data")


def validate_esp(esp, stock):
    if esp.stat().st_size != ESP_BYTES:
        raise ValueError(f"ESP must be exactly {ESP_BYTES // MIB} MiB")
    with esp.open("rb") as stream:
        if stream.read(512)[:510] == b"\x00" * 510:
            raise ValueError("ESP image is empty")
        stream.seek(0)
        head = stream.read(97)
    if head[71:82] != b"MRR_ESP    " or head[82:90] != b"FAT32   ":
        raise ValueError("ESP is not the MRR FAT32 image")
    total_sectors = struct.unpack_from("<I", head, 32)[0]
    if total_sectors != ESP_BYTES // 512:
        raise ValueError("ESP BPB total sectors do not match the v3 ESP size")
    # The stock image must genuinely be embedded in the FAT as a file.
    with esp.open("rb") as stream:
        esp_data = stream.read()
    with stock.open("rb") as stream:
        stock_data = stream.read()
    needle = stock_data[:65536]
    offset = esp_data.find(needle)
    while offset != -1:
        if esp_data[offset:offset + STOCK_BYTES] == stock_data:
            return
        offset = esp_data.find(needle, offset + 1)
    raise ValueError(f"ESP does not contain the stock image as {STOCK_NAME}")


def digest_region(stream, size):
    digest = hashlib.sha256()
    while size:
        chunk = stream.read(min(size, MIB))
        if not chunk:
            raise ValueError("truncated image")
        digest.update(chunk)
        size -= len(chunk)
    return digest.hexdigest()


def pack(esp, stock, output):
    esp, stock, output = map(Path, (esp, stock, output))
    if output.resolve() in (esp.resolve(), stock.resolve()):
        raise ValueError("output must not overwrite an input")
    validate_stock(stock)
    validate_esp(esp, stock)
    with stock.open("rb") as stream:
        stock_hash = digest_region(stream, STOCK_BYTES)
    with esp.open("rb") as stream:
        esp_hash = digest_region(stream, ESP_BYTES)
    if not (ESP_BYTES <= FB_OFFSET and FB_OFFSET + 4096 + 1600 * 2560 * 4 < DIAG_OFFSET
            and DIAG_OFFSET + 4096 <= PATCH_BYTES):
        raise ValueError("overlapping patch regions")
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as stream:
        temporary = Path(stream.name)
    try:
        with temporary.open("w+b") as stream:
            stream.truncate(PATCH_BYTES)
            with esp.open("rb") as source:
                shutil.copyfileobj(source, stream, MIB)
            stream.flush()
            stream.seek(0)
            if digest_region(stream, ESP_BYTES) != esp_hash:
                raise ValueError("embedded ESP verification failed")
        temporary.replace(output)
    finally:
        temporary.unlink(missing_ok=True)
    manifest = dict(layout_version=3, stock_location="esp-file",
                    stock_path=f"/{STOCK_NAME}", stock_sha256=stock_hash,
                    esp_sha256=esp_hash, stock_bytes=STOCK_BYTES,
                    framebuffer_offset=FB_OFFSET, diagnostic_offset=DIAG_OFFSET,
                    hardware_validated=False,
                    requires="permanent UEFI build without AutoReturnDxe; "
                             "never pair with an AutoReturn v2 UEFI")
    output.with_suffix(".json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Offline v3 permanent patch verified: {output}; hardware validation pending")


if __name__ == "__main__":
    try:
        pack(*sys.argv[1:])
    except (ValueError, OSError) as error:
        raise SystemExit(f"error: {error}")
