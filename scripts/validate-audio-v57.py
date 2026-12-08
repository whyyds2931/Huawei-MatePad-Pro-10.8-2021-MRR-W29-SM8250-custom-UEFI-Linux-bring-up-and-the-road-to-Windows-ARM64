#!/usr/bin/env python3
"""Offline safety gate for the v57 MRR-W29 capture candidate.

This intentionally checks source/configuration invariants only.  It never
opens a device, changes a partition, or treats a timeout as success.
"""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
kernel = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "linux"
dt = root / "dts/sm8250-huawei-mrr-w29-gpu-audio-capture-v57.dts"
frag = root / "config/mrr-w29-audio-capture-v57.fragment"

def fail(msg: str) -> None:
    raise SystemExit(f"v57 audio validation failed: {msg}")

if not dt.is_file() or not frag.is_file():
    fail("candidate DTS or config fragment is missing")

dt_text = dt.read_text()
if 'compatible = "huawei,mrr-kona-snd"' not in dt_text:
    fail("MRR machine compatible is not selected")
if 'qcom,sm8250-sndcard' in dt_text:
    fail("generic sm8250 machine driver is present in the candidate")
if re.search(r"(?m)^\s*qcom,mrr-audio-compat\s*;", dt_text):
    fail("timeout-compat marker remains in the candidate overlay")
if 'sm8250-huawei-mrr-w29-gpu-audio-adsp-mic.dts' not in dt_text:
    fail("candidate is not based on the ADSP-only microphone graph")
if '/delete-node/ wcd-playback-dai-link;' not in dt_text:
    fail("capture-only overlay does not remove the inherited playback backend")
if '&lpass_tlmm' not in dt_text or 'status = "okay"' not in dt_text:
    fail("LPASS pinctrl supplier is not explicitly enabled")

cfg = frag.read_text()
required_y = [
    "CONFIG_QRTR=y", "CONFIG_QCOM_APR=y", "CONFIG_SOUNDWIRE=y",
    "CONFIG_SND_SOC_QDSP6_AFE=y", "CONFIG_SND_SOC_QDSP6_ROUTING=y",
    "CONFIG_SND_SOC_WCD938X=y", "CONFIG_SND_SOC_WCD938X_SDW=y",
]
for item in required_y:
    if item not in cfg:
        fail(f"missing built-in dependency: {item}")
if "CONFIG_SND_SOC_MRR_KONA=m" not in cfg:
    fail("machine driver is not a late-loadable module")
if "CONFIG_SND_SOC_SM8250" in cfg and "# CONFIG_SND_SOC_SM8250 is not set" not in cfg:
    fail("generic SM8250 machine driver is enabled")

markers = {
    kernel / "sound/soc/qcom/qdsp6/q6afe.c": [
        "AFE_MODULE_GROUP_DEVICE", "ctrl_invert_sync_pulse",
    ],
    kernel / "sound/soc/qcom/qdsp6/q6afe.h": ["ctrl_invert_sync"],
    kernel / "sound/soc/qcom/qdsp6/q6afe-dai.c": ["ctrl_data_delay"],
    kernel / "sound/soc/qcom/qdsp6/q6routing.c": [
        "SNDRV_PCM_FORMAT_S32_LE", "bits_per_sample = 32",
    ],
    kernel / "sound/soc/qcom/sm8250.c": [
        "PRI_TDM_BCLK_RATE", "PRI_TDM_SLOTS",
    ],
}
for path, wanted in markers.items():
    if not path.is_file():
        fail(f"kernel source is missing {path}")
    text = path.read_text(errors="replace")
    for marker in wanted:
        if marker not in text:
            fail(f"community audio patch marker missing: {path.name}: {marker}")

q6afe = (kernel / "sound/soc/qcom/qdsp6/q6afe.c").read_text(errors="replace")
for forbidden in ("MRR AFE parameter acknowledgement timed out; continuing",
                  "LPASS hardware vote", "LPASS clock"):
    if forbidden in q6afe:
        fail("timeout/firmware-vote swallowing patch is still present")

print("v57 offline audio safety gate passed")
