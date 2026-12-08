#!/usr/bin/env python3
"""Build consolidated-v7 by replacing only the userdata F2FS module in v6.

The v6 kernel/DTB restore the early USB serial path, but its ramdisk inherited
the obsolete 5.4 MiB f2fs_mrr_userdata.ko whose MRR append-journal path fails
with -117 on this device.  The r9 module below was loaded live on the same v6
kernel and mounted/unmounted /dev/sda41 read-write successfully twice.
"""
from pathlib import Path
import gzip
import hashlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v6-camusb"
OUT = ROOT / "out" / "arch-flash-consolidated-v7-f2fs-r9"
WORK = OUT / "_work"
MODULE = ROOT / "out" / "_v12mods" / "f2fs_mrr_userdata.ko"
REPLACER = ROOT / "scripts" / "replace-initrd-module.py"
INSPECTOR = ROOT / "scripts" / "inspect-initramfs.py"
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"
EXPECTED_MODULE_SHA256 = "6220b1ace290a1d34a2a9145fcaa46370ad3e26e54cc7c675ff49f2b959c463e"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def wsl_path(path: Path) -> str:
    s = str(path.resolve()).replace("\\", "/")
    if len(s) >= 2 and s[1] == ":":
        s = "/mnt/" + s[0].lower() + s[2:]
    return s


def main() -> None:
    base_rec = BASE / "recovery-consolidated-v6-camusb.img"
    base_vb = BASE / "recovery_vbmeta-consolidated-v6-camusb-unlocked.img"
    base_ramdisk = BASE / "_work" / "ramdisk.img"
    base_kernel = BASE / "_work" / "kernel.gz"
    base_dtb = BASE / "_work" / "board.dtb"
    for path in (base_rec, base_vb, base_ramdisk, base_kernel, base_dtb,
                 MODULE, REPLACER, INSPECTOR, MKIMAGE):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")
    if sha(MODULE) != EXPECTED_MODULE_SHA256:
        raise SystemExit(f"unexpected r9 module sha256: {sha(MODULE)}")

    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(base_kernel, WORK / "kernel.gz")
    shutil.copy2(base_dtb, WORK / "board.dtb")
    subprocess.run([sys.executable, str(REPLACER), str(base_ramdisk),
                    str(MODULE), str(WORK / "ramdisk.img")], check=True)

    extracted = WORK / "f2fs_mrr_userdata.ko"
    subprocess.run([sys.executable, str(INSPECTOR), "get",
                    str(WORK / "ramdisk.img"),
                    "lib/modules/f2fs_mrr_userdata.ko", "--out", str(extracted)],
                   check=True)
    if sha(extracted) != EXPECTED_MODULE_SHA256:
        raise SystemExit("module extraction verification failed")
    if sha(WORK / "kernel.gz") != sha(base_kernel):
        raise SystemExit("kernel changed unexpectedly")
    if sha(WORK / "board.dtb") != sha(base_dtb):
        raise SystemExit("DTB changed unexpectedly")

    diff = subprocess.run([sys.executable, str(INSPECTOR), "diff",
                           str(base_ramdisk), str(WORK / "ramdisk.img")],
                          check=True, text=True, capture_output=True).stdout
    changed = [line.strip() for line in diff.splitlines() if line.strip().startswith("~")]
    if len(changed) != 1 or "lib/modules/f2fs_mrr_userdata.ko" not in changed[0]:
        raise SystemExit("ramdisk diff is not limited to the F2FS module:\n" + diff)

    its = f'''/dts-v1/;

/ {{
  description = "MRR-W29 consolidated v7 USB serial plus F2FS r9";
  #address-cells = <1>;
  images {{
    kernel {{
      data = /incbin/("{wsl_path(WORK / 'kernel.gz')}");
      type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip";
      load = <0xa0000000>; entry = <0xa0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    ramdisk {{
      data = /incbin/("{wsl_path(WORK / 'ramdisk.img')}");
      type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none";
      load = <0xc0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    fdt {{
      data = /incbin/("{wsl_path(WORK / 'board.dtb')}");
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
    subprocess.run(["wsl.exe", wsl_path(MKIMAGE), "-f",
                    wsl_path(WORK / "fit.its"), wsl_path(WORK / "fit.img")],
                   check=True)

    fit = (WORK / "fit.img").read_bytes()
    fit_offset = 0x2000000
    recovery_size = 0x6000000
    if len(fit) > recovery_size - fit_offset:
        raise SystemExit(f"FIT too large: {len(fit)}")
    base = base_rec.read_bytes()
    recovery = base[:fit_offset] + fit
    recovery += b"\0" * (recovery_size - len(recovery))
    rec = OUT / "recovery-consolidated-v7-f2fs-r9.img"
    vb = OUT / "recovery_vbmeta-consolidated-v7-f2fs-r9-unlocked.img"
    rec.write_bytes(recovery)
    shutil.copy2(base_vb, vb)

    sums = f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n"
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "RAMDISK-DIFF.txt").write_text(diff, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v7 F2FS r9 recovery\n"
        "Derived from consolidated-v6-camusb. Kernel and DTB are byte-identical.\n"
        "Only lib/modules/f2fs_mrr_userdata.ko changes in the ramdisk.\n"
        f"r9 module sha256: {EXPECTED_MODULE_SHA256}\n"
        "The r9 module was live-verified on v6 with two successful rw mount/unmount cycles.\n"
        "No super, userdata, or patch image is included or written.\n" + sums,
        encoding="utf-8", newline="\n")
    print(diff, end="")
    print(sums, end="")


if __name__ == "__main__":
    main()
