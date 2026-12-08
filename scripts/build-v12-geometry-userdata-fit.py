#!/usr/bin/env python3
"""Replace only the userdata F2FS module in the UUID-auto v12 recovery."""

from pathlib import Path
import gzip
import hashlib
import importlib.util


ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "fit-rekey-v12" / "auto"
OUT = ROOT / "out" / "fit-rekey-v12-geometry"
WORK = OUT / "_work"
MODULE = ROOT / ".scratch" / "f2fs-userdata-geometry" / "f2fs_mrr_userdata.ko"
MODULE_PATH = b"lib/modules/f2fs_mrr_userdata.ko"

spec = importlib.util.spec_from_file_location(
    "rekey", ROOT / "scripts" / "rekey-arch-fit.py"
)
rekey = importlib.util.module_from_spec(spec)
assert spec.loader
spec.loader.exec_module(rekey)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> None:
    fit = (BASE / "fit-auto.img").read_bytes()
    recovery = (BASE / "recovery-auto.img").read_bytes()
    module = MODULE.read_bytes()
    parts = rekey.fit_parts(fit)
    hashes = rekey.fit_hashes(fit)
    for name in ("images/kernel", "images/ramdisk", "images/fdt"):
        if sha(parts[name]) != hashes.get(name):
            raise SystemExit(f"source FIT hash mismatch: {name}")

    cpio = gzip.decompress(parts["images/ramdisk"])
    old_module = rekey.cpio_get(cpio, MODULE_PATH)
    if old_module is None:
        raise SystemExit(f"missing initramfs entry: {MODULE_PATH.decode()}")
    new_cpio, count = rekey.cpio_replace(cpio, {MODULE_PATH: module})
    if count != 1:
        raise SystemExit(f"module replacement count: {count}")
    new_ramdisk = gzip.compress(new_cpio, compresslevel=9, mtime=0)

    WORK.mkdir(parents=True, exist_ok=True)
    payloads = {
        "kernel": WORK / "Image.gz",
        "ramdisk": WORK / "ramdisk.img",
        "fdt": WORK / "board.dtb",
    }
    payloads["kernel"].write_bytes(parts["images/kernel"])
    payloads["ramdisk"].write_bytes(new_ramdisk)
    payloads["fdt"].write_bytes(parts["images/fdt"])

    out_fit = WORK / "fit.img"
    rekey.build_fit(
        {key: str(value) for key, value in payloads.items()},
        "MRR-W29 v12 dynamic userdata UUID and geometry-locked F2FS",
        str(out_fit),
        str(ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"),
    )
    rebuilt = out_fit.read_bytes()
    if len(rebuilt) > rekey.MAX_FIT_SIZE:
        raise SystemExit("rebuilt FIT exceeds recovery payload area")
    checked = rekey.fit_parts(rebuilt)
    if checked["images/kernel"] != parts["images/kernel"]:
        raise SystemExit("kernel changed")
    if checked["images/fdt"] != parts["images/fdt"]:
        raise SystemExit("DTB changed")
    check_cpio = gzip.decompress(checked["images/ramdisk"])
    if rekey.cpio_get(check_cpio, MODULE_PATH) != module:
        raise SystemExit("rebuilt FIT lost replacement module")
    conf = rekey.cpio_get(check_cpio, b"etc/arch-image.conf") or b""
    if b"MRR_USERDATA_UUID=auto" not in conf:
        raise SystemExit("rebuilt FIT lost UUID-auto configuration")

    out_recovery = OUT / "recovery-v12-geometry-userdata.img"
    out_recovery.write_bytes(
        recovery[: rekey.FIT_OFFSET]
        + rebuilt
        + bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - len(rebuilt))
    )
    sums = (
        f"{sha(out_recovery.read_bytes())}  {out_recovery.name}\n"
        f"{sha(module)}  f2fs_mrr_userdata.ko\n"
    )
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "v12 kernel and DTB unchanged; UUID-auto ramdisk with geometry-locked "
        "userdata F2FS module.\n" + sums,
        encoding="utf-8",
        newline="\n",
    )
    print(sums, end="")


if __name__ == "__main__":
    main()
