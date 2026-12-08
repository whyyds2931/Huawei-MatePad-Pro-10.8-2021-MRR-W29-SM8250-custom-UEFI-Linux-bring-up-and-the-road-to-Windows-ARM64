#!/usr/bin/env python3
"""Static checks for the MRR-W29 GPU/audio feature DTB source."""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
text = (root / "dts/sm8250-huawei-mrr-w29-gpu-audio.dts").read_text()
errors = []
for needle in ("&gpu {", "&gmu {", "&gpu_zap_shader {", "&adsp {", "&sound {",
               'compatible = "nxp,tfa9895"', "tfa_pl", "tfa_pr", "tfa_sl", "tfa_sr",
               "PRIMARY_TDM_RX_0", 'firmware-name = "qcom/sm8250/huawei/mrr-w29/a650_zap.mdt"',
               'firmware-name = "qcom/sm8250/huawei/mrr-w29/adsp.mdt"',
               'firmware-name = "qcom/sm8250/huawei/mrr-w29/slpi.mdt"',
               'firmware-name = "qcom/sm8250/huawei/mrr-w29/cdsp.mdt"',
               'firmware-name = "qcom/sm8250/huawei/mrr-w29/venus.mdt"'):
    if needle not in text:
        errors.append(f"feature profile is missing {needle}")
for needle in ('compatible = "awinic,aw88261"', 'compatible = "goodix,gtx8"'):
    if needle in text:
        errors.append(f"feature profile still contains placeholder {needle}")
# The official MRR VA source and the DBY-W09 port both put all four NXP amps
# on the same SM8250 controller.  Keeping this invariant here prevents an
# accidental reintroduction of the old split i2c1/i2c3 placeholder topology.
if text.count('compatible = "nxp,tfa9895"') != 4:
    errors.append("expected exactly four nxp,tfa9895 nodes")
if text.count("reg = <0x34>") != 1 or text.count("reg = <0x35>") != 1 \
        or text.count("reg = <0x36>") != 1 or text.count("reg = <0x37>") != 1:
    errors.append("SmartPA addresses must be exactly 0x34, 0x35, 0x36 and 0x37")
if "&i2c1" in text and 'status = "disabled"' not in text.split("&i2c1", 1)[1].split("};", 1)[0]:
    errors.append("MRR SmartPA profile must not enable i2c1")
if errors:
    for error in errors:
        print(f"error: {error}")
    raise SystemExit(1)
print("GPU/audio feature DTS validation passed")
