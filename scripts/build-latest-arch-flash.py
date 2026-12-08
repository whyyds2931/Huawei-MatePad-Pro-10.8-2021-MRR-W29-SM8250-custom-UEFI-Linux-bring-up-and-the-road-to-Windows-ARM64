#!/usr/bin/env python3
"""Build the latest all-in-one Arch payload from the mic4/OTG12 baseline.

The mic4-smp2p13 kernel, DTB and initramfs carry the current audio, radio,
brightness, suspend and OTG state.  Only the userdata writer UUID and the
Arch mount helper are replaced; the rest of that validated payload stays
byte-for-byte unchanged.
"""
from pathlib import Path
import hashlib, importlib.util, subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "mic4-smp2p13"
OUT = ROOT / "out" / "arch-flash-latest-mic4-arch-uuidfix"
WORK = OUT / "_work"
SRC = BASE / "initramfs-mic4-loopfix.img"
WRITER = ROOT / "out" / "f2fs_mrr_userdata-r8-fix.ko"
REC = BASE / "recovery-mic4-smp2p13.img"
VB = BASE / "recovery_vbmeta-mic4-smp2p13-unlocked.img"

spec = importlib.util.spec_from_file_location("rekey", ROOT / "scripts" / "rekey-arch-fit.py")
rekey = importlib.util.module_from_spec(spec); assert spec.loader; spec.loader.exec_module(rekey)

def main():
    for p in (SRC, WRITER, REC, VB):
        if not p.is_file(): raise SystemExit(f"missing {p}")
    OUT.mkdir(parents=True, exist_ok=False); WORK.mkdir()
    patched = WORK / "initramfs-writer.img"
    subprocess.run(["python", str(ROOT / "scripts" / "replace-initrd-module.py"),
                    str(SRC), str(WRITER), str(patched)], check=True)
    patched2 = WORK / "initramfs-final.img"
    subprocess.run(["python", str(ROOT / "scripts" / "replace-initrd-file.py"),
                    str(patched), "bin/mrr-mount-arch",
                    str(ROOT / "scripts" / "mount-arch-image.sh"), str(patched2)], check=True)
    rec = REC.read_bytes()
    fit = rec[rekey.FIT_OFFSET:]
    fit = fit[:int.from_bytes(fit[4:8], "big")]
    parts = rekey.fit_parts(fit)
    (WORK / "kernel.gz").write_bytes(parts["images/kernel"])
    (WORK / "ramdisk.img").write_bytes(patched2.read_bytes())
    (WORK / "board.dtb").write_bytes(parts["images/fdt"])
    newfit = WORK / "fit.img"
    rekey.build_fit({"kernel": str(WORK / "kernel.gz"), "ramdisk": str(WORK / "ramdisk.img"), "fdt": str(WORK / "board.dtb")},
                    "MRR-W29 latest mic4/OTG12 Arch UUID fix", str(newfit),
                    str(ROOT / "build/u-boot-2026.10/tools/mkimage"))
    outrec = OUT / "recovery-latest-mic4-arch-uuidfix.img"
    outrec.write_bytes(rec[:rekey.FIT_OFFSET] + newfit.read_bytes() +
                       bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - newfit.stat().st_size))
    outvb = OUT / "recovery_vbmeta-latest-mic4-arch-uuidfix-unlocked.img"
    outvb.write_bytes(VB.read_bytes())
    (OUT / "STATUS.txt").write_text(
        "Latest mic4-smp2p13 + OTG12 + stable desktop baseline with only the "
        "userdata UUID writer and Arch mount helper repaired. Kernel, DTB, "
        "audio, Wi-Fi, brightness, suspend, USB and touch payloads are from "
        "the validated mic4 baseline.\n", encoding="utf-8")
    (OUT / "SHA256SUMS").write_text("".join(
        f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (outrec, outvb)), encoding="ascii")
    print(outrec); print(outvb)

if __name__ == "__main__": main()
