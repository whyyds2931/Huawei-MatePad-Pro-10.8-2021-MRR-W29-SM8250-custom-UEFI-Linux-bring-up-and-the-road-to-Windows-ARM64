#!/usr/bin/env python3
"""Build v9: repair and verify the nested Arch ext4 image before mounting it.

The v8 hardware baseline is preserved byte-for-byte.  This candidate adds the
known static ARM64 e2fsck and changes only mrr-mount-arch so the nested image is
repaired while unmounted.  A failed repair leaves the device in the diagnostic
shell with USB serial instead of mounting an inconsistent root filesystem.
"""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v8-audio-dual-backlight"
OUT = ROOT / "out" / "arch-flash-consolidated-v9-fsck"
WORK = OUT / "_work"
REPLACER = ROOT / "scripts" / "replace-initrd-file.py"
ADDER = ROOT / "scripts" / "add-initrd-file.py"
INSPECTOR = ROOT / "scripts" / "inspect-initramfs.py"
MOUNT_SCRIPT = ROOT / ".scratch" / "mrr-mount-arch"
E2FSCK = Path("C:/mrr-backup/tools/_e2fsck")
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"
R9_SHA256 = "6220b1ace290a1d34a2a9145fcaa46370ad3e26e54cc7c675ff49f2b959c463e"
E2FSCK_SHA256 = "e628d75ac182d92602980053a3be587c6302e3c0e9b174b2c010ae7bf9ffd38a"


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


def fdtget(dtb: Path, node: str, prop: str, fmt: str) -> str:
    return subprocess.check_output(
        ["wsl.exe", "-e", "fdtget", "-t", fmt, wsl_path(dtb), node, prop],
        text=True).strip()


def main() -> None:
    base_rec = BASE / "recovery-consolidated-v8-audio-dual-backlight.img"
    base_vb = BASE / "recovery_vbmeta-consolidated-v8-audio-dual-backlight-unlocked.img"
    base_ramdisk = BASE / "_work" / "ramdisk.img"
    base_kernel = BASE / "_work" / "kernel.gz"
    base_dtb = BASE / "_work" / "board.dtb"
    for path in (base_rec, base_vb, base_ramdisk, base_kernel, base_dtb,
                 REPLACER, ADDER, INSPECTOR, MOUNT_SCRIPT, E2FSCK, MKIMAGE):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")

    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(base_kernel, WORK / "kernel.gz")
    shutil.copy2(base_dtb, WORK / "board.dtb")
    if sha(E2FSCK) != E2FSCK_SHA256:
        raise SystemExit(f"unexpected static e2fsck sha256: {sha(E2FSCK)}")
    stage1 = WORK / "ramdisk-e2fsck.img"
    subprocess.run([sys.executable, str(ADDER), str(base_ramdisk),
                    "bin/e2fsck", str(E2FSCK), str(stage1), "--mode", "0755"],
                   check=True)
    subprocess.run([sys.executable, str(REPLACER), str(stage1),
                    "bin/mrr-mount-arch", str(MOUNT_SCRIPT),
                    str(WORK / "ramdisk.img")], check=True)

    dtb = WORK / "board.dtb"
    if sha(dtb) != sha(base_dtb):
        raise SystemExit("DTB changed unexpectedly")
    if fdtget(dtb, "/sound", "pinctrl-0", "x") != "102":
        raise SystemExit("v8 Primary audio pinctrl was not preserved")
    if fdtget(dtb, "/sound/speaker-dai-link/cpu", "sound-dai", "x") != "104 18":
        raise SystemExit("v8 Primary TDM CPU DAI was not preserved")

    diff = subprocess.run([sys.executable, str(INSPECTOR), "diff",
                           str(base_ramdisk), str(WORK / "ramdisk.img")],
                          check=True, text=True, capture_output=True).stdout
    changed = [line.strip() for line in diff.splitlines() if line.strip().startswith("~")]
    added = [line.strip() for line in diff.splitlines() if line.strip().startswith("+")]
    if len(changed) != 1 or "bin/mrr-mount-arch" not in changed[0]:
        raise SystemExit("unexpected changed files in ramdisk:\n" + diff)
    if len(added) != 1 or "bin/e2fsck" not in added[0]:
        raise SystemExit("unexpected ramdisk diff:\n" + diff)
    r9 = WORK / "f2fs_mrr_userdata.ko"
    subprocess.run([sys.executable, str(INSPECTOR), "get",
                    str(WORK / "ramdisk.img"),
                    "lib/modules/f2fs_mrr_userdata.ko", "--out", str(r9)],
                   check=True)
    if sha(r9) != R9_SHA256:
        raise SystemExit("F2FS r9 was not preserved")
    if sha(WORK / "kernel.gz") != sha(base_kernel):
        raise SystemExit("kernel changed unexpectedly")

    its = f'''/dts-v1/;

/ {{
  description = "MRR-W29 consolidated v9 offline rootfs repair";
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
    if len(fit) > 0x6000000 - 0x2000000:
        raise SystemExit(f"FIT too large: {len(fit)}")
    recovery = base_rec.read_bytes()[:0x2000000] + fit
    recovery += b"\0" * (0x6000000 - len(recovery))
    rec = OUT / "recovery-consolidated-v9-fsck.img"
    vb = OUT / "recovery_vbmeta-consolidated-v9-fsck-unlocked.img"
    rec.write_bytes(recovery)
    shutil.copy2(base_vb, vb)
    sums = f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n"
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "RAMDISK-DIFF.txt").write_text(diff, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v9 offline ext4 repair recovery\n"
        "Base: v8 (working USB serial, F2FS r9, audio and paired RT8555).\n"
        "Kernel and DTB are byte-identical to v8.\n"
        "Ramdisk: add static ARM64 e2fsck and gate Arch mount on repair+verification.\n"
        "No super, userdata, or patch image is included or written.\n" + sums,
        encoding="utf-8", newline="\n")
    print(diff, end="")
    print("kernel", sha(WORK / "kernel.gz"))
    print("dtb", sha(WORK / "board.dtb"))
    print(sums, end="")


if __name__ == "__main__":
    main()
