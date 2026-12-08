#!/usr/bin/env python3
"""Build v12: DWC3 dual-role plus a 60 second deferred-probe window.

V11 proved Type-C and usb-role support but moved MDSS just past the original
10 second deferred-probe deadline, leaving the device on simpledrm.  V12 keeps
the v11 ramdisk and DT byte-identical while using a kernel whose only extra
configuration change is CONFIG_DRIVER_DEFERRED_PROBE_TIMEOUT=60.
"""
from pathlib import Path
import hashlib
import os
import shutil
import subprocess


ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v11-usb-dual-kernel"
OUT = Path(os.environ.get(
    "MRR_V12_OUT",
    str(ROOT / "out" / "arch-flash-consolidated-v12-usb-dual-probe60"),
))
WORK = OUT / "_work"
NEW_KERNEL = Path(
    r"\\wsl.localhost\Ubuntu-22.04\home\whyyds\matepad-linux-build"
    r"\arch\arm64\boot\Image.gz"
)
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"

OLD_KERNEL_SHA256 = "60b3b46b86b80c958669093ddccc3126358b27ec2aeb1631cda460311a42c1eb"
NEW_KERNEL_SHA256 = "7e9947b9c92031039df613a5fad92e86558bdd76fbcc3d4cba9d395979c22df6"
RAMDISK_SHA256 = "1865fe4bbf1032e5c9359f537cca124cf60d8cc94e4d46cac505d7712f7f3e73"
DTB_SHA256 = "6f6c6a4cc495f4eddff56a776584745f8671bd48994b9459a34ee67306ff7db1"
VBMETA_SHA256 = "fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58"


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def require_hash(path: Path, expected: str) -> None:
    if not path.is_file():
        raise SystemExit(f"missing build input: {path}")
    actual = sha(path)
    if actual != expected:
        raise SystemExit(f"unexpected sha256 for {path}: {actual}, expected {expected}")


def wsl_path(path: Path) -> str:
    value = str(path.resolve()).replace("\\", "/")
    if len(value) >= 2 and value[1] == ":":
        value = "/mnt/" + value[0].lower() + value[2:]
    return value


def main() -> None:
    base_recovery = BASE / "recovery-consolidated-v11-usb-dual-kernel.img"
    base_vbmeta = BASE / "recovery_vbmeta-consolidated-v11-usb-dual-kernel-unlocked.img"
    base_kernel = BASE / "_work" / "kernel.gz"
    base_ramdisk = BASE / "_work" / "ramdisk.img"
    base_dtb = BASE / "_work" / "board.dtb"

    for path in (base_recovery, MKIMAGE):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")
    require_hash(base_kernel, OLD_KERNEL_SHA256)
    require_hash(base_ramdisk, RAMDISK_SHA256)
    require_hash(base_dtb, DTB_SHA256)
    require_hash(base_vbmeta, VBMETA_SHA256)
    require_hash(NEW_KERNEL, NEW_KERNEL_SHA256)

    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(NEW_KERNEL, WORK / "kernel.gz")
    shutil.copy2(base_ramdisk, WORK / "ramdisk.img")
    shutil.copy2(base_dtb, WORK / "board.dtb")

    its = f'''/dts-v1/;
/ {{
  description = "MRR-W29 consolidated v12 USB dual-role probe60";
  #address-cells = <1>;
  images {{
    kernel {{ data = /incbin/("{wsl_path(WORK / 'kernel.gz')}"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 {{ algo = "sha256"; }}; }};
    ramdisk {{ data = /incbin/("{wsl_path(WORK / 'ramdisk.img')}"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 {{ algo = "sha256"; }}; }};
    fdt {{ data = /incbin/("{wsl_path(WORK / 'board.dtb')}"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 {{ algo = "sha256"; }}; }};
  }};
  configurations {{ default = "conf-1"; conf-1 {{ kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 {{ algo = "sha256"; }}; }}; }};
}};
'''
    (WORK / "fit.its").write_text(its, encoding="utf-8", newline="\n")
    subprocess.run(
        ["wsl.exe", wsl_path(MKIMAGE), "-f", wsl_path(WORK / "fit.its"),
         wsl_path(WORK / "fit.img")],
        check=True,
    )
    fit = (WORK / "fit.img").read_bytes()
    if len(fit) > 0x6000000 - 0x2000000:
        raise SystemExit(f"FIT exceeds recovery payload area: {len(fit)} bytes")

    recovery_data = base_recovery.read_bytes()[:0x2000000] + fit
    recovery_data += b"\0" * (0x6000000 - len(recovery_data))
    recovery = OUT / "recovery-consolidated-v12-usb-dual-probe60.img"
    vbmeta = OUT / "recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img"
    recovery.write_bytes(recovery_data)
    shutil.copy2(base_vbmeta, vbmeta)

    sums = f"{sha(recovery)}  {recovery.name}\n{sha(vbmeta)}  {vbmeta.name}\n"
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v12 USB dual-role probe60 candidate\n"
        "Base: v11 dual-role kernel lineage, v10 DT, v9 fsck ramdisk.\n"
        "Kernel delta from v11: deferred-probe timeout 10 -> 60 seconds.\n"
        "Required runtime gate: COM/UDC, card*-DSI-1 connected, Plasma/KWin.\n"
        f"kernel {sha(WORK / 'kernel.gz')}\n"
        f"ramdisk {sha(WORK / 'ramdisk.img')}\n"
        f"dtb {sha(WORK / 'board.dtb')}\n"
        "No super, userdata, patch or boot partition writes.\n" + sums,
        encoding="utf-8",
        newline="\n",
    )
    print("kernel", sha(WORK / "kernel.gz"))
    print("ramdisk", sha(WORK / "ramdisk.img"))
    print("dtb", sha(WORK / "board.dtb"))
    print(sums, end="")


if __name__ == "__main__":
    main()
