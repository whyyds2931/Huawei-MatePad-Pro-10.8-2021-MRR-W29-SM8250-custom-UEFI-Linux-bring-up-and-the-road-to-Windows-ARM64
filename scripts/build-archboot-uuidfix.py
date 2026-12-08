#!/usr/bin/env python3
"""Repack the verified v30 Arch boot FIT with the current userdata UUID fix."""
from pathlib import Path
import gzip, hashlib, importlib.util, os

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-arch-disp-v30-archboot"
OUT = ROOT / "out" / "arch-flash-arch-disp-v30-archboot-uuidfix3"
WORK = OUT / "_work"
SRC = BASE / "v30-initramfs.img"
FIX = ROOT / "out" / "f2fs_mrr_userdata-r8-fix-7.2.0plus.ko"

spec = importlib.util.spec_from_file_location("rekey", ROOT / "scripts" / "rekey-arch-fit.py")
rekey = importlib.util.module_from_spec(spec); assert spec.loader; spec.loader.exec_module(rekey)

def main():
    OUT.mkdir(parents=True, exist_ok=False); WORK.mkdir()
    # Use the v30 initramfs (desktop/Arch handoff) and replace only its writer
    # module and userdata mount helper with the current UUID-compatible files.
    import subprocess
    patched = WORK / "initramfs.img"
    subprocess.run(["python", str(ROOT / "scripts" / "replace-initrd-module.py"), str(SRC), str(FIX), str(patched)], check=True)
    patched2 = WORK / "initramfs-final.img"
    subprocess.run(["python", str(ROOT / "scripts" / "replace-initrd-file.py"), str(patched), "bin/mrr-mount-arch", str(ROOT / "scripts" / "mount-arch-image.sh"), str(patched2)], check=True)

    rec = (BASE / "recovery-arch-disp-v30-archboot.img").read_bytes()
    fit = rec[rekey.FIT_OFFSET:]
    fit = fit[:int.from_bytes(fit[4:8], "big")]
    parts = rekey.fit_parts(fit)
    (WORK / "kernel.gz").write_bytes(parts["images/kernel"])
    (WORK / "ramdisk.img").write_bytes(patched2.read_bytes())
    (WORK / "board.dtb").write_bytes(parts["images/fdt"])
    newfit = WORK / "fit.img"
    rekey.build_fit({"kernel": str(WORK / "kernel.gz"), "ramdisk": str(WORK / "ramdisk.img"), "fdt": str(WORK / "board.dtb")}, "MRR-W29 v30 Arch UUID fix", str(newfit), str(ROOT / "build/u-boot-2026.10/tools/mkimage"))
    outrec = OUT / "recovery-arch-disp-v30-archboot-uuidfix.img"
    outrec.write_bytes(rec[:rekey.FIT_OFFSET] + newfit.read_bytes() + bytes(rekey.RECOVERY_SIZE - rekey.FIT_OFFSET - newfit.stat().st_size))
    vb = OUT / "recovery_vbmeta-arch-disp-v30-archboot-uuidfix-unlocked.img"
    vb.write_bytes((BASE / "recovery_vbmeta-arch-disp-v30-archboot-unlocked.img").read_bytes())
    (OUT / "SHA256SUMS").write_text("".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n" for p in (outrec, vb)), encoding="ascii")
    print(outrec); print(vb)

if __name__ == "__main__": main()
