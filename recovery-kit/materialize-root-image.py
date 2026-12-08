#!/usr/bin/env python3
"""Materialize an ext4 root image from one gzip or ordered segNN.gz files."""
import argparse
import gzip
import hashlib
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--gzip", type=Path)
    source.add_argument("--segments-dir", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--expected-sha256")
    args = parser.parse_args()

    if args.gzip:
        inputs = [args.gzip.resolve()]
    else:
        inputs = sorted(args.segments_dir.resolve().glob("seg*.gz"))
        if not inputs:
            raise SystemExit("no seg*.gz files found")
        expected_names = [f"seg{i:02d}.gz" for i in range(len(inputs))]
        if [path.name for path in inputs] != expected_names:
            raise SystemExit("segments must be contiguous from seg00.gz")

    output = args.output.resolve()
    partial = output.with_suffix(output.suffix + ".partial")
    if output.exists() or partial.exists():
        raise SystemExit(f"refusing to overwrite output or partial: {output}")

    digest = hashlib.sha256()
    total = 0
    try:
        with partial.open("wb") as target:
            for path in inputs:
                with gzip.open(path, "rb") as stream:
                    for chunk in iter(lambda: stream.read(8 << 20), b""):
                        target.write(chunk)
                        digest.update(chunk)
                        total += len(chunk)
            target.flush()
        actual = digest.hexdigest()
        if args.expected_sha256 and actual.lower() != args.expected_sha256.lower():
            raise RuntimeError(f"raw SHA256 mismatch: {actual}")
        partial.replace(output)
        output.with_suffix(output.suffix + ".sha256").write_text(
            f"{actual} *{output.name}\n", encoding="ascii")
        print(f"ROOT_IMAGE_READY bytes={total} sha256={actual} path={output}")
    except Exception:
        partial.unlink(missing_ok=True)
        raise


if __name__ == "__main__":
    main()
