#!/usr/bin/env python3
"""Offline safety gate for the v58 MRR-W29 microphone candidate.

This checks the source topology and, when a DTB is supplied, the compiled
properties.  It never opens a device or treats static evidence as runtime
proof.
"""
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
dt = root / "dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v58.dts"
dtb = Path(sys.argv[2]) if len(sys.argv) > 2 else None

def fail(msg: str) -> None:
    raise SystemExit(f"v58 audio validation failed: {msg}")

if not dt.is_file():
    fail("candidate DTS is missing")
text = dt.read_text()
for marker in (
    '#include "sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dts"',
    '/delete-property/ clocks;',
    '/delete-property/ clock-names;',
    '&lpass_tlmm',
    'status = "okay"',
    '"AMIC1", "MIC BIAS1"',
    '"MIC BIAS1", "Analog Mic1"',
    '"AMIC2", "MIC BIAS2"',
    '"MIC BIAS2", "Analog Mic2"',
    '"AMIC3", "MIC BIAS1"',
    '"MIC BIAS1", "Analog Mic3"',
    '"AMIC4", "MIC BIAS3"',
    '"MIC BIAS3", "Analog Mic4"',
    '"AMIC5", "MIC BIAS3"',
    '"MIC BIAS3", "Analog Mic5"',
    '"TX SWR_ADC3", "ADC4_OUTPUT"',
):
    if marker not in text:
        fail(f"missing topology marker: {marker}")
if re.search(r"(?m)^\s*clock-names\s*=", text):
    fail("LPASS pinctrl clock-names deletion was accidentally reintroduced")
if re.search(r"(?m)^\s*clocks\s*=", text):
    fail("LPASS pinctrl clocks deletion was accidentally reintroduced")
if "wcd-playback-dai-link" in text:
    fail("capture-only candidate must not add a playback backend")

# Reuse the v57 kernel/config gate; it covers the shared module and firmware
# prerequisites without duplicating its patch-marker list here.
subprocess.run([sys.executable, str(root / "scripts/validate-audio-v57.py"),
                sys.argv[1] if len(sys.argv) > 1 else str(root / "linux")],
               check=True)

if dtb is not None:
    if not dtb.is_file() or dtb.stat().st_size == 0:
        fail(f"compiled DTB is missing: {dtb}")
    try:
        def fdtget(*args: str) -> str:
            return subprocess.check_output(["fdtget", "-t", "s", str(dtb), *args],
                                           text=True, stderr=subprocess.STDOUT).strip()
        if fdtget("/soc@0/pinctrl@33c0000", "status") != "okay":
            fail("compiled LPASS pinctrl is not okay")
        if fdtget("/sound", "compatible") != "huawei,mrr-kona-snd":
            fail("compiled DTB does not select the MRR machine driver")
        routing = fdtget("/sound", "audio-routing")
        for route in ("Analog Mic1", "Analog Mic2", "Analog Mic3", "Analog Mic4", "Analog Mic5",
                      "MIC BIAS1", "MIC BIAS2", "MIC BIAS3", "ADC4_OUTPUT"):
            if route not in routing:
                fail(f"compiled audio-routing is missing {route}")
    except FileNotFoundError:
        fail("fdtget is required for compiled-DTB validation")
    except subprocess.CalledProcessError as exc:
        fail(f"cannot read compiled DTB with fdtget: {exc.output.strip()}")

print("v58 offline audio safety gate passed")
