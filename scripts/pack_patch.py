#!/usr/bin/env python3
"""Offline patch layout v2. No device access; validate before replacing output."""
import hashlib
import json
from pathlib import Path
import shutil
import struct
import sys
import tempfile

MIB = 1024 * 1024
ESP_BYTES = 64 * MIB
STOCK_OFFSET = 64 * MIB
STOCK_BYTES = 96 * MIB
MARKER = b"STOCKB02!"
FB_OFFSET = 192 * MIB
DIAG_OFFSET = 208 * MIB
PATCH_BYTES = 256 * MIB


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
    if esp.stat().st_size != ESP_BYTES:
        raise ValueError("ESP must be exactly 64 MiB")
    validate_stock(stock)
    if not (STOCK_OFFSET + len(MARKER) + STOCK_BYTES < FB_OFFSET
            and FB_OFFSET + 4096 + 1600 * 2560 * 4 < DIAG_OFFSET
            and DIAG_OFFSET + 4096 <= PATCH_BYTES):
        raise ValueError("overlapping patch regions")
    output.parent.mkdir(parents=True, exist_ok=True)
    with stock.open("rb") as stream:
        stock_hash = digest_region(stream, STOCK_BYTES)
    with esp.open("rb") as stream:
        esp_hash = digest_region(stream, ESP_BYTES)
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as stream:
        temporary = Path(stream.name)
    try:
        with temporary.open("w+b") as stream:
            stream.truncate(PATCH_BYTES)
            with esp.open("rb") as source:
                shutil.copyfileobj(source, stream, MIB)
            stream.seek(STOCK_OFFSET)
            stream.write(MARKER)
            with stock.open("rb") as source:
                shutil.copyfileobj(source, stream, MIB)
            stream.flush()
            stream.seek(STOCK_OFFSET + len(MARKER))
            if digest_region(stream, STOCK_BYTES) != stock_hash:
                raise ValueError("embedded full boot backup verification failed")
            stream.seek(0)
            if digest_region(stream, ESP_BYTES) != esp_hash:
                raise ValueError("embedded ESP verification failed")
        temporary.replace(output)
    finally:
        temporary.unlink(missing_ok=True)
    manifest = dict(layout_version=2, stock_sha256=stock_hash, esp_sha256=esp_hash,
                    stock_bytes=STOCK_BYTES, stock_offset=STOCK_OFFSET,
                    marker=MARKER.decode(), framebuffer_offset=FB_OFFSET,
                    diagnostic_offset=DIAG_OFFSET, hardware_validated=False,
                    requires="matching rebuilt AutoReturnDxe v2; never pair with old UEFI")
    output.with_suffix(".json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Offline v2 patch verified: {output}; hardware validation pending")


if __name__ == "__main__":
    try:
        pack(*sys.argv[1:])
    except (ValueError, OSError) as error:
        raise SystemExit(f"error: {error}")
