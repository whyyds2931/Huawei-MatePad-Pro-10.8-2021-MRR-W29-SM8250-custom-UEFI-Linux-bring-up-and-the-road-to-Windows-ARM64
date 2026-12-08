#!/usr/bin/env python3
"""Build consolidated-v6 with the last verified camera-era USB topology.

The framebuffer diagnostic proved that the current OTG/USB3 graph leaves
a600000.usb in deferred probe with "dwc3: failed to initialize core" and no
UDC.  This candidate keeps the v4 gadget-capable kernel and current ramdisk,
but copies the USB topology that produced ttyGS0 in camss-v11:

* USB2 PHY only and high-speed peripheral mode
* qcom,select-utmi-as-pipe-clk on the Qualcomm glue
* DWC3 register span 0xcd00
* no role-switch graph dependency
* PM8150B Type-C controller disabled for this diagnostic device path
"""
from pathlib import Path
import hashlib
import importlib.util

ROOT = Path(__file__).resolve().parents[1]
BASE_SCRIPT = ROOT / "scripts" / "build-consolidated-v5-usbperipheral.py"
spec = importlib.util.spec_from_file_location("v5_builder", BASE_SCRIPT)
v5 = importlib.util.module_from_spec(spec)
assert spec.loader
spec.loader.exec_module(v5)

v5.OUT = ROOT / "out" / "arch-flash-consolidated-v6-camusb"
v5.WORK = v5.OUT / "_work"
_v5_patch = v5.patch_dtb


def run_fdt(*args: str, check: bool = True) -> None:
    import subprocess
    subprocess.run(["wsl.exe", "-e", "fdtput", *args], check=check,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def patch_dtb(dtb: Path) -> None:
    _v5_patch(dtb)
    p = v5.wsl_path(dtb)
    glue = "/soc@0/usb@a6f8800"
    dwc3 = glue + "/usb@a600000"
    typec = "/soc@0/spmi@c440000/pmic@2/typec@1500"
    # Empty value creates the boolean property used by the verified camera DT.
    run_fdt(p, glue, "qcom,select-utmi-as-pipe-clk")
    run_fdt("-t", "x", p, dwc3, "reg", "0", "a600000", "0", "cd00")
    run_fdt("-r", p, dwc3 + "/ports", check=False)
    run_fdt("-t", "s", p, typec, "status", "disabled")


v5.patch_dtb = patch_dtb


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    v5.main()
    old_rec = v5.OUT / "recovery-consolidated-v5-usbperipheral.img"
    old_vb = v5.OUT / "recovery_vbmeta-consolidated-v5-usbperipheral-unlocked.img"
    rec = v5.OUT / "recovery-consolidated-v6-camusb.img"
    vb = v5.OUT / "recovery_vbmeta-consolidated-v6-camusb-unlocked.img"
    old_rec.replace(rec)
    old_vb.replace(vb)
    (v5.OUT / "SHA256SUMS").write_text(
        f"{sha(rec)}  {rec.name}\n{sha(vb)}  {vb.name}\n",
        encoding="utf-8", newline="\n")
    (v5.OUT / "STATUS.txt").write_text(
        "MRR-W29 consolidated v6 camera-era USB recovery\n"
        "Kernel and ramdisk are byte-identical to consolidated-v4.\n"
        "Only the DT USB topology changes to the camss-v11 verified path:\n"
        "USB2 peripheral/high-speed, UTMI pipe clock, reg span 0xcd00, no\n"
        "role-switch graph, and PM8150B Type-C disabled.\n"
        "No super, userdata or patch image is included or written.\n"
        f"recovery sha256: {sha(rec)}\n"
        f"vbmeta sha256: {sha(vb)}\n",
        encoding="utf-8", newline="\n")
    print(rec)
    print(vb)
    print("dtb", sha(v5.WORK / "board.dtb"))


if __name__ == "__main__":
    main()
