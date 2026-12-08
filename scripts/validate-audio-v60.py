#!/usr/bin/env python3
"""Offline gate for the v60 recovery-safe audio DTB."""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
dt = root / "dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v60.dts"
dtb = Path(sys.argv[2]) if len(sys.argv) > 2 else None
text = dt.read_text()
for marker in ('#include "sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dts"',
               '&sound { status = "disabled"; };',
               '&adsp { status = "disabled"; };',
               '&rxmacro { status = "disabled"; };'):
    if marker not in text:
        raise SystemExit(f"v60 validation failed: missing {marker}")
if dtb:
    def fdtget(path, prop):
        return subprocess.check_output(["fdtget", "-t", "s", str(dtb), path, prop], text=True).strip()
    if fdtget("/sound", "status") != "disabled":
        raise SystemExit("v60 validation failed: sound graph is not disabled")
print("v60 recovery-safe audio validation passed")
