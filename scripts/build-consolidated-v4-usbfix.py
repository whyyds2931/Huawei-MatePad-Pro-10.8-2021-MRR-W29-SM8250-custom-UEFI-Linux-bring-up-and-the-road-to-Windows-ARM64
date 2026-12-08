#!/usr/bin/env python3
"""Build the consolidated-v4 recovery with the diagnostic USB gadget kernel.

The v3 DTB and initramfs are retained byte-for-byte.  Only the kernel is
replaced with the incrementally rebuilt image whose DWC3 gadget half and EUD
driver are enabled, restoring g_serial/ttyGS0 before userspace starts.
"""
from pathlib import Path
import hashlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v3"
OUT = ROOT / "out" / "arch-flash-consolidated-v4-usbfix"
WORK = OUT / "_work"
KERNEL = Path("/home/whyyds/matepad-linux-build/arch/arm64/boot/Image.gz")
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"

def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()

def main() -> None:
    for path in (
        BASE / "recovery-consolidated-v3.img",
        BASE / "recovery_vbmeta-consolidated-v3-unlocked.img",
        BASE / "_work" / "board.dtb",
        BASE / "_work" / "ramdisk.img",
        KERNEL,
        MKIMAGE,
    ):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")

    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(KERNEL, WORK / "kernel.gz")
    shutil.copy2(BASE / "_work" / "board.dtb", WORK / "board.dtb")
    shutil.copy2(BASE / "_work" / "ramdisk.img", WORK / "ramdisk.img")

    its = f'''/dts-v1/;

/ {{
  description = "MRR-W29 consolidated v4 (USB gadget recovery)";
  #address-cells = <1>;
  images {{
    kernel {{
      data = /incbin/("{(WORK / 'kernel.gz').as_posix()}");
      type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip";
      load = <0xa0000000>; entry = <0xa0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    ramdisk {{
      data = /incbin/("{(WORK / 'ramdisk.img').as_posix()}");
      type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none";
      load = <0xc0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    fdt {{
      data = /incbin/("{(WORK / 'board.dtb').as_posix()}");
      type = "flat_dt"; arch = "arm64"; compression = "none";
      load = <0x96000000>; hash-1 {{ algo = "sha256"; }};
    }};
  }};
  configurations {{
    default = "conf-1";
    conf-1 {{ kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 {{ algo = "sha256"; }}; }};
  }};
}};
'''
    (WORK / "fit.its").write_text(its, encoding="utf-8", newline="\n")
    subprocess.run([str(MKIMAGE), "-f", str(WORK / "fit.its"), str(WORK / "fit.img")], check=True)

    base = (BASE / "recovery-consolidated-v3.img").read_bytes()
    fit = (WORK / "fit.img").read_bytes()
    if len(fit) > 0x6000000 - 0x2000000:
        raise SystemExit(f"FIT too large: {len(fit)}")
    recovery = base[:0x2000000] + fit
    recovery += b"\0" * (0x6000000 - len(recovery))
    (OUT / "recovery-consolidated-v4-usbfix.img").write_bytes(recovery)
    shutil.copy2(BASE / "recovery_vbmeta-consolidated-v3-unlocked.img",
                 OUT / "recovery_vbmeta-consolidated-v4-usbfix-unlocked.img")
    sums = [
        f"{sha(OUT / 'recovery-consolidated-v4-usbfix.img')}  recovery-consolidated-v4-usbfix.img",
        f"{sha(OUT / 'recovery_vbmeta-consolidated-v4-usbfix-unlocked.img')}  recovery_vbmeta-consolidated-v4-usbfix-unlocked.img",
    ]
    (OUT / "SHA256SUMS").write_text("\n".join(sums) + "\n", encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v4 USB gadget repair\n"
        "Kernel rebuilt from the v3 kernel tree with CONFIG_USB_DWC3_GADGET=y and CONFIG_USB_QCOM_EUD=m.\n"
        "DTB and initramfs are byte-for-byte copied from consolidated-v3.\n"
        "No super/userdata image is included; only recovery and recovery_vbmeta are flashed.\n"
        + "\n".join(sums) + "\n",
        encoding="utf-8", newline="\n",
    )
    print("recovery:", sha(OUT / "recovery-consolidated-v4-usbfix.img"))
    print("vbmeta:", sha(OUT / "recovery_vbmeta-consolidated-v4-usbfix-unlocked.img"))
    print("kernel:", sha(KERNEL))

if __name__ == "__main__":
    main()
