#!/usr/bin/env python3
"""Combine the verified restore initramfs with the verified USB-safe DTB."""
import gzip
import hashlib
import importlib.util
import os
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "mic4-smp2p13"
SAFE = ROOT / "out" / "usb-safe-cluster" / "mic4-usb-safe-cluster.dtb"
RESTORE = Path(os.environ.get("MRR_RESTORE_INITRD", ROOT / "out" / "restore-esp" / "restore-INITRD-current.img"))
OUT = ROOT / "out" / "usb-restore-cluster"
WORK = OUT / "_work"
FIT = WORK / "fit.img"

spec = importlib.util.spec_from_file_location("rekey", ROOT / "scripts" / "rekey-arch-fit.py")
rekey = importlib.util.module_from_spec(spec)
assert spec.loader
spec.loader.exec_module(rekey)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    WORK.mkdir(parents=True, exist_ok=True)
    rec = (BASE / "recovery-mic4-smp2p13.img").read_bytes()
    old_fit = rec[rekey.FIT_OFFSET:]
    old_fit = old_fit[:int.from_bytes(old_fit[4:8], "big")]
    parts = rekey.fit_parts(old_fit)
    ramdisk = RESTORE.read_bytes()
    raw_kernel = OUT / "Image-nogserial"
    kernel = (gzip.compress(raw_kernel.read_bytes(), 9, mtime=0)
              if raw_kernel.exists() else parts["images/kernel"])
    (WORK / "Image.gz").write_bytes(kernel)
    (WORK / "ramdisk.img").write_bytes(ramdisk)
    (WORK / "board.dtb").write_bytes(SAFE.read_bytes())
    rekey.build_fit({"kernel": str(WORK / "Image.gz"),
                     "ramdisk": str(WORK / "ramdisk.img"),
                     "fdt": str(WORK / "board.dtb")},
                    "MRR-W29 USB NCM restore shell", str(FIT),
                    str(ROOT / "build/u-boot-2026.10/tools/mkimage"))
    out_rec = OUT / "recovery-usb-restore-cluster.img"
    out_rec.write_bytes(rec[:rekey.FIT_OFFSET] + FIT.read_bytes() +
                        bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - FIT.stat().st_size))
    vb = OUT / "recovery_vbmeta-usb-restore-cluster-unlocked.img"
    vb.write_bytes((BASE / "recovery_vbmeta-mic4-smp2p13-unlocked.img").read_bytes())
    sums = "".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (out_rec, vb))
    (OUT / "SHA256SUMS").write_text(sums, encoding="ascii")
    print(out_rec)
    print(vb)


if __name__ == "__main__":
    main()
