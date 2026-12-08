#!/usr/bin/env python3
"""Offline gate for the v59 MRR WCD capture candidate."""
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
dt = root / "dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v59.dts"
kernel = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "linux"
dtb = Path(sys.argv[2]) if len(sys.argv) > 2 else None

def fail(msg):
    raise SystemExit(f"v59 audio validation failed: {msg}")

text = dt.read_text()
for marker in (
    '#include "sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dts"',
    'qcom,mrr-lpass-preconfigured;',
    '&i2c1 { status = "disabled"; };',
    '&i2c3 { status = "disabled"; };',
    '&vamacro { status = "okay"; };',
    '&txmacro { status = "okay"; };',
):
    if marker not in text:
        fail(f"missing marker: {marker}")
if re.search(r"qcom,mrr-audio-compat", text):
    fail("legacy timeout-swallow marker remains")
patch = (kernel / "sound/soc/qcom/qdsp6/q6afe.c").read_text(errors="replace")
for marker in ("qcom,mrr-lpass-preconfigured", "MRR preconfigured LPASS vote"):
    if marker not in patch:
        fail(f"scoped LPASS compatibility is absent: {marker}")
for forbidden in ("MRR AFE parameter acknowledgement timed out; continuing",
                  "MRR AFE port parameter acknowledgement timed out; continuing",
                  "MRR AFE port start acknowledgement timed out; continuing"):
    if forbidden in patch:
        fail("AFE timeout swallowing remains")
if dtb:
    if not dtb.is_file() or not dtb.stat().st_size:
        fail("compiled DTB missing")
    def fdtget(path, prop):
        return subprocess.check_output(["fdtget", "-t", "s", str(dtb), path, prop], text=True).strip()
    if fdtget("/sound", "compatible") != "huawei,mrr-kona-snd":
        fail("compiled DTB does not select MRR machine")
print("v59 offline audio safety gate passed")
