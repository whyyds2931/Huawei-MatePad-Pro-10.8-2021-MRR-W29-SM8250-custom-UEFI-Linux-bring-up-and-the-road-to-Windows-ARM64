#!/usr/bin/env python3
"""Build a userdata-independent A/B image with the mic4 DT and safe USB2 cluster."""
import hashlib
import os
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "out" / "mic4-smp2p13" / "mic4-otg10.dtb"
OUT = ROOT / "out" / "usb-safe-cluster"
DTB = OUT / "mic4-usb-safe-cluster.dtb"


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def put_string(node, prop, value):
    run("fdtput", "-t", "s", str(DTB), node, prop, value)


def delete(node, prop):
    subprocess.run(("fdtput", "-d", str(DTB), node, prop),
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    shutil.copy2(BASE, DTB)
    wrapper = "/soc@0/usb@a6f8800"
    dwc = wrapper + "/usb@a600000"
    qmp = "/soc@0/phy@88e8000"
    typec = "/soc@0/spmi@c440000/pmic@2/typec@1500"
    otg_vbus = "/soc@0/geniqup@9c0000/i2c@984000/otg-vbus@75"

    # This is the complete dependency set used by the verified USB2 DTB.
    # Merely changing dr_mode leaves the PIPE/QMP/Type-C graph active and was
    # proven insufficient by the port-priority A/B image.
    run("fdtput", str(DTB), wrapper, "qcom,select-utmi-as-pipe-clk")
    put_string(dwc, "dr_mode", "peripheral")
    put_string(dwc, "maximum-speed", "high-speed")
    run("fdtput", "-t", "x", str(DTB), dwc, "phys", "c2")
    put_string(dwc, "phy-names", "usb2-phy")
    delete(dwc, "usb-role-switch")
    delete(dwc, "role-switch-default-mode")
    put_string(qmp, "status", "disabled")
    put_string(typec, "status", "disabled")
    put_string(otg_vbus, "status", "disabled")

    env = os.environ.copy()
    env["SERIAL_SHELL_OUT"] = str(OUT)
    env["SERIAL_KERNEL_FIT"] = str(ROOT / "out" / "mic4-smp2p13" / "fit-mic4-smp2p13.img")
    env["SERIAL_DTB"] = str(DTB)
    run("python3", str(ROOT / "scripts" / "build-serial-shell-recovery.py"), env=env)
    with (OUT / "USB-DTB-SHA256.txt").open("w", encoding="ascii") as f:
        f.write(hashlib.sha256(DTB.read_bytes()).hexdigest() + "  " + DTB.name + "\n")
    print(OUT)


if __name__ == "__main__":
    main()
