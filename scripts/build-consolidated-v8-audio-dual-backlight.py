#!/usr/bin/env python3
"""Build v8: keep v7 USB/F2FS, restore verified audio and paired RT8555.

Consolidated v3 incorrectly enabled the KTZ8866 node and changed the sound
pinctrl to the Tertiary group while leaving the CPU DAI on Primary TDM.  Live
playback then made all four AW88262 amplifiers fail to start.  Project hardware
evidence identifies two RT8555 devices as the real backlight.  This candidate
restores the v2 DT properties and the v2 paired-RT8555 initramfs loader while
retaining v7 byte-for-byte everywhere else.
"""
from pathlib import Path
import hashlib
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v7-f2fs-r9"
OUT = ROOT / "out" / "arch-flash-consolidated-v8-audio-dual-backlight"
WORK = OUT / "_work"
REPLACER = ROOT / "scripts" / "replace-initrd-file.py"
INSPECTOR = ROOT / "scripts" / "inspect-initramfs.py"
BACKLIGHT_LOADER = ROOT / "out" / "mrr-start-backlight-v2"
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"
R9_SHA256 = "6220b1ace290a1d34a2a9145fcaa46370ad3e26e54cc7c675ff49f2b959c463e"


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
    base_rec = BASE / "recovery-consolidated-v7-f2fs-r9.img"
    base_vb = BASE / "recovery_vbmeta-consolidated-v7-f2fs-r9-unlocked.img"
    base_ramdisk = BASE / "_work" / "ramdisk.img"
    base_kernel = BASE / "_work" / "kernel.gz"
    base_dtb = BASE / "_work" / "board.dtb"
    for path in (base_rec, base_vb, base_ramdisk, base_kernel, base_dtb,
                 REPLACER, INSPECTOR, BACKLIGHT_LOADER, MKIMAGE):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")

    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(base_kernel, WORK / "kernel.gz")
    shutil.copy2(base_dtb, WORK / "board.dtb")
    subprocess.run([sys.executable, str(REPLACER), str(base_ramdisk),
                    "bin/mrr-start-backlight", str(BACKLIGHT_LOADER),
                    str(WORK / "ramdisk.img")], check=True)

    dtb = WORK / "board.dtb"
    subprocess.run(["wsl.exe", "-e", "fdtput", "-t", "x", wsl_path(dtb),
                    "/sound", "pinctrl-0", "102"], check=True)
    subprocess.run(["wsl.exe", "-e", "fdtput", "-t", "s", wsl_path(dtb),
                    "/soc@0/geniqup@ac0000/i2c@a8c000/backlight@11",
                    "status", "disabled"], check=True)
    if fdtget(dtb, "/sound", "pinctrl-0", "x") != "102":
        raise SystemExit("sound pinctrl verification failed")
    if fdtget(dtb, "/sound/speaker-dai-link/cpu", "sound-dai", "x") != "104 18":
        raise SystemExit("Primary TDM CPU DAI changed unexpectedly")
    if fdtget(dtb, "/soc@0/geniqup@ac0000/i2c@a8c000/backlight@11",
              "status", "s") != "disabled":
        raise SystemExit("KTZ8866 disable verification failed")

    diff = subprocess.run([sys.executable, str(INSPECTOR), "diff",
                           str(base_ramdisk), str(WORK / "ramdisk.img")],
                          check=True, text=True, capture_output=True).stdout
    changed = [line.strip() for line in diff.splitlines() if line.strip().startswith("~")]
    if len(changed) != 1 or "bin/mrr-start-backlight" not in changed[0]:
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
  description = "MRR-W29 consolidated v8 audio plus paired RT8555";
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
    rec = OUT / "recovery-consolidated-v8-audio-dual-backlight.img"
    vb = OUT / "recovery_vbmeta-consolidated-v8-audio-dual-backlight-unlocked.img"
    rec.write_bytes(recovery)
    shutil.copy2(base_vb, vb)
    sums = f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n"
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "RAMDISK-DIFF.txt").write_text(diff, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v8 audio + paired RT8555 recovery\n"
        "Base: v7 (working USB serial and F2FS r9). Kernel is byte-identical.\n"
        "DT changes: sound pinctrl 0x137 -> verified Primary 0x102; KTZ8866 disabled.\n"
        "Ramdisk change: restore the verified paired-RT8555 loader from v2.\n"
        "No super, userdata, or patch image is included or written.\n" + sums,
        encoding="utf-8", newline="\n")
    print(diff, end="")
    print("kernel", sha(WORK / "kernel.gz"))
    print("dtb", sha(WORK / "board.dtb"))
    print(sums, end="")


if __name__ == "__main__":
    main()
