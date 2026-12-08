#!/usr/bin/env python3
"""Build v10: restore Type-C/OTG while preserving the verified v9 USB2 core.

The old OTG10 DT enabled QMP USB3 and enlarged the DWC3 MMIO range; that path
regressed on the consolidated kernel and removed the UDC/COM port.  V10 keeps
the exact v9 kernel, ramdisk, USB2 PHY, UTMI clock and 0xcd00 DWC3 range.  It
only enables the PM8150B Type-C controller and connects its USB2 role-switch
graph to DWC3, with peripheral as the safe default.
"""
from pathlib import Path
import hashlib
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "arch-flash-consolidated-v9-fsck"
OUT = ROOT / "out" / "arch-flash-consolidated-v10-usb2-dual-role"
WORK = OUT / "_work"
MKIMAGE = ROOT / "build" / "u-boot-2026.10" / "tools" / "mkimage"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def wsl_path(path: Path) -> str:
    value = str(path.resolve()).replace("\\", "/")
    if len(value) >= 2 and value[1] == ":":
        value = "/mnt/" + value[0].lower() + value[2:]
    return value


def fdtput(dtb: Path, *args: str) -> None:
    subprocess.run(["wsl.exe", "-e", "fdtput", *args, wsl_path(dtb)], check=True)


def run_fdt(dtb: Path, args: list[str]) -> None:
    command = ["wsl.exe", "-e", "fdtput"] + args[:]
    command.insert(command.index(wsl_path(dtb)) if wsl_path(dtb) in command else 2,
                   wsl_path(dtb))
    subprocess.run(command, check=True)


def put(dtb: Path, *args: str) -> None:
    subprocess.run(["wsl.exe", "-e", "fdtput", *args[:2], wsl_path(dtb), *args[2:]],
                   check=True)


def main() -> None:
    base_rec = BASE / "recovery-consolidated-v9-fsck.img"
    base_vb = BASE / "recovery_vbmeta-consolidated-v9-fsck-unlocked.img"
    inputs = [base_rec, base_vb, BASE / "_work/kernel.gz",
              BASE / "_work/ramdisk.img", BASE / "_work/board.dtb", MKIMAGE]
    for path in inputs:
        if not path.is_file():
            raise SystemExit(f"missing build input: {path}")
    if OUT.exists():
        shutil.rmtree(OUT)
    WORK.mkdir(parents=True)
    for name in ("kernel.gz", "ramdisk.img", "board.dtb"):
        shutil.copy2(BASE / "_work" / name, WORK / name)

    dtb = WORK / "board.dtb"
    p = wsl_path(dtb)
    glue = "/soc@0/usb@a6f8800"
    dwc3 = glue + "/usb@a600000"
    ports = dwc3 + "/ports"
    ep = ports + "/port@0/endpoint"
    typec = "/soc@0/spmi@c440000/pmic@2/typec@1500"
    connector_ep = typec + "/connector/ports/port@0/endpoint"
    chosen = "/chosen"

    commands = [
        ["fdtput", "-t", "s", p, dwc3, "dr_mode", "otg"],
        ["fdtput", "-t", "s", p, dwc3, "maximum-speed", "high-speed"],
        ["fdtput", "-t", "s", p, dwc3, "role-switch-default-mode", "peripheral"],
        ["fdtput", p, dwc3, "usb-role-switch"],
        ["fdtput", "-c", p, ports],
        ["fdtput", "-t", "x", p, ports, "#address-cells", "1"],
        ["fdtput", "-t", "x", p, ports, "#size-cells", "0"],
        ["fdtput", "-c", p, ports + "/port@0"],
        ["fdtput", "-t", "x", p, ports + "/port@0", "reg", "0"],
        ["fdtput", "-c", p, ep],
        ["fdtput", "-t", "x", p, ep, "phandle", "202"],
        ["fdtput", "-t", "x", p, ep, "remote-endpoint", "203"],
        ["fdtput", "-t", "x", p, connector_ep, "remote-endpoint", "202"],
        ["fdtput", "-t", "s", p, typec, "status", "okay"],
        ["fdtput", "-t", "s", p, chosen, "mrr,usb10-safe-role", "usb2-typec"],
    ]
    for command in commands:
        subprocess.run(["wsl.exe", "-e"] + command, check=True)

    checks = {
        (dwc3, "dr_mode", "s"): "otg",
        (dwc3, "maximum-speed", "s"): "high-speed",
        (typec, "status", "s"): "okay",
        (ep, "phandle", "x"): "202",
        (ep, "remote-endpoint", "x"): "203",
    }
    for (node, prop, kind), expected in checks.items():
        actual = subprocess.check_output(
            ["wsl.exe", "-e", "fdtget", "-t", kind, p, node, prop], text=True).strip()
        if actual != expected:
            raise SystemExit(f"DT verification failed: {node} {prop}={actual!r}")
    reg = subprocess.check_output(
        ["wsl.exe", "-e", "fdtget", "-t", "x", p, dwc3, "reg"], text=True).strip()
    phys = subprocess.check_output(
        ["wsl.exe", "-e", "fdtget", "-t", "x", p, dwc3, "phys"], text=True).strip()
    phy_names = subprocess.check_output(
        ["wsl.exe", "-e", "fdtget", "-t", "s", p, dwc3, "phy-names"], text=True).strip()
    if reg != "0 a600000 0 cd00" or phys != "c2" or phy_names != "usb2-phy":
        raise SystemExit(f"unsafe USB3 regression: reg={reg} phys={phys} names={phy_names}")

    its = f'''/dts-v1/;
/ {{
  description = "MRR-W29 consolidated v10 USB2 Type-C dual role";
  #address-cells = <1>;
  images {{
    kernel {{ data = /incbin/("{wsl_path(WORK / 'kernel.gz')}"); type = "kernel"; arch = "arm64"; os = "linux"; compression = "gzip"; load = <0xa0000000>; entry = <0xa0000000>; hash-1 {{ algo = "sha256"; }}; }};
    ramdisk {{ data = /incbin/("{wsl_path(WORK / 'ramdisk.img')}"); type = "ramdisk"; arch = "arm64"; os = "linux"; compression = "none"; load = <0xc0000000>; hash-1 {{ algo = "sha256"; }}; }};
    fdt {{ data = /incbin/("{p}"); type = "flat_dt"; arch = "arm64"; compression = "none"; load = <0x96000000>; hash-1 {{ algo = "sha256"; }}; }};
  }};
  configurations {{ default = "conf-1"; conf-1 {{ kernel = "kernel"; ramdisk = "ramdisk"; fdt = "fdt"; hash-1 {{ algo = "sha256"; }}; }}; }};
}};
'''
    (WORK / "fit.its").write_text(its, encoding="utf-8", newline="\n")
    subprocess.run(["wsl.exe", wsl_path(MKIMAGE), "-f", wsl_path(WORK / "fit.its"),
                    wsl_path(WORK / "fit.img")], check=True)
    fit = (WORK / "fit.img").read_bytes()
    if len(fit) > 0x6000000 - 0x2000000:
        raise SystemExit("FIT exceeds recovery payload area")
    image = base_rec.read_bytes()[:0x2000000] + fit
    image += b"\0" * (0x6000000 - len(image))
    rec = OUT / "recovery-consolidated-v10-usb2-dual-role.img"
    vb = OUT / "recovery_vbmeta-consolidated-v10-usb2-dual-role-unlocked.img"
    rec.write_bytes(image)
    shutil.copy2(base_vb, vb)
    sums = f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n"
    (OUT / "SHA256SUMS").write_text(sums, encoding="utf-8", newline="\n")
    (OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v10 USB2 Type-C dual-role candidate\n"
        "Base v9 kernel and ramdisk are byte-identical. DT-only USB role change.\n"
        "Preserved: USB2 PHY, UTMI pipe clock, 0xcd00 DWC3 range, high-speed.\n"
        "Enabled: DWC3 OTG role switch and PM8150B Type-C with peripheral default.\n"
        "No super, userdata or patch partition writes.\n" + sums,
        encoding="utf-8", newline="\n")
    print("kernel", sha(WORK / "kernel.gz"))
    print("ramdisk", sha(WORK / "ramdisk.img"))
    print("dtb", sha(dtb))
    print(sums, end="")


if __name__ == "__main__":
    main()
