#!/usr/bin/env python3
"""Build a USB-peripheral diagnostic variant of consolidated-v4.

The v4 kernel already contains the DWC3 gadget and g_serial support, but its
DT keeps the controller in OTG/super-speed role negotiation.  On this board
that can leave the UDC unbound before userspace, which removes both adb and
ttyGS0.  This candidate changes only the active DWC3 child node to the known
working USB2 peripheral path; kernel, initramfs, rootfs, audio and display
payloads remain byte-for-byte identical to v4.
"""
from pathlib import Path
import hashlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v4-usbfix"
OUT = ROOT / "out" / "arch-flash-consolidated-v5-usbperipheral"
WORK = OUT / "_work"
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def wsl_path(path: Path) -> str:
    # wslpath on this host receives Windows paths without a drive separator
    # when invoked through PowerShell; construct the mounted workspace path
    # explicitly so fdtput always addresses the copied DTB.
    s = str(path.resolve()).replace("\\", "/")
    if len(s) >= 2 and s[1] == ":":
        s = "/mnt/" + s[0].lower() + s[2:]
    return s


def patch_dtb(dtb: Path) -> None:
    p = wsl_path(dtb)
    node = "/soc@0/usb@a6f8800/usb@a600000"
    cmds = [
        ["fdtput", "-t", "s", p, node, "role-switch-default-mode", "peripheral"],
        ["fdtput", "-t", "s", p, node, "dr_mode", "peripheral"],
        ["fdtput", "-t", "s", p, node, "maximum-speed", "high-speed"],
        ["fdtput", "-d", p, node, "usb-role-switch"],
        ["fdtput", "-t", "x", p, node, "phys", "c2"],
        ["fdtput", "-t", "s", p, node, "phy-names", "usb2-phy"],
    ]
    for cmd in cmds:
        # Deleting an absent property is harmless for the generated DTB.
        subprocess.run(["wsl.exe", "-e"] + cmd, check=False,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main() -> None:
    for path in (
        BASE / "recovery-consolidated-v4-usbfix.img",
        BASE / "recovery_vbmeta-consolidated-v4-usbfix-unlocked.img",
        BASE / "_work" / "board.dtb",
        BASE / "_work" / "ramdisk.img",
        BASE / "_work" / "kernel.gz",
        MKIMAGE,
    ):
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")

    if OUT.exists():
        # This is a generated output directory; never touch source payloads.
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    shutil.copy2(BASE / "_work" / "kernel.gz", WORK / "kernel.gz")
    shutil.copy2(BASE / "_work" / "board.dtb", WORK / "board.dtb")
    shutil.copy2(BASE / "_work" / "ramdisk.img", WORK / "ramdisk.img")
    patch_dtb(WORK / "board.dtb")

    kernel_wsl = wsl_path(WORK / "kernel.gz")
    ramdisk_wsl = wsl_path(WORK / "ramdisk.img")
    dtb_wsl = wsl_path(WORK / "board.dtb")
    its = f'''/dts-v1/;

/ {{
  description = "MRR-W29 consolidated v5 USB2 peripheral diagnostic";
  #address-cells = <1>;
  images {{
    kernel {{
      data = /incbin/("{kernel_wsl}");
      type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip";
      load = <0xa0000000>; entry = <0xa0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    ramdisk {{
      data = /incbin/("{ramdisk_wsl}");
      type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none";
      load = <0xc0000000>; hash-1 {{ algo = "sha256"; }};
    }};
    fdt {{
      data = /incbin/("{dtb_wsl}");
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
    # mkimage is the Linux build-tool binary, so invoke it inside WSL while
    # passing the workspace files through /mnt/h.
    subprocess.run([
        "wsl.exe", wsl_path(MKIMAGE), "-f", wsl_path(WORK / "fit.its"),
        wsl_path(WORK / "fit.img")
    ], check=True)

    base = (BASE / "recovery-consolidated-v4-usbfix.img").read_bytes()
    fit = (WORK / "fit.img").read_bytes()
    fit_offset = 0x2000000
    recovery_size = 0x6000000
    if len(fit) > recovery_size - fit_offset:
        raise SystemExit(f"FIT too large: {len(fit)}")
    recovery = base[:fit_offset] + fit
    recovery += b"\0" * (recovery_size - len(recovery))
    rec = OUT / "recovery-consolidated-v5-usbperipheral.img"
    rec.write_bytes(recovery)
    vb = OUT / "recovery_vbmeta-consolidated-v5-usbperipheral-unlocked.img"
    shutil.copy2(BASE / "recovery_vbmeta-consolidated-v4-usbfix-unlocked.img", vb)
    (OUT / "SHA256SUMS").write_text(
        f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n",
        encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v5 USB peripheral diagnostic\n"
        "Derived byte-for-byte from v4 kernel/initramfs; DT only forces the active\n"
        "DWC3 child to USB2 peripheral mode and removes usb-role-switch.\n"
        "No super/userdata writes. Flash recovery_vbmeta then recovery, and boot\n"
        "with fastboot reboot recovery. ttyGS0/getty should be available before\n"
        "the Arch desktop handoff.\n" +
        f"recovery sha256: {sha(rec)}\n" + f"vbmeta sha256: {sha(vb)}\n",
        encoding="utf-8", newline="\n")
    print(rec)
    print(vb)
    print("dtb", sha(WORK / "board.dtb"))


if __name__ == "__main__":
    main()
