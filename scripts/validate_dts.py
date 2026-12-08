#!/usr/bin/env python3
"""Static checks for the MRR-W29 DTS before a long kernel build starts."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
board = (root / "dts/sm8250-huawei-mrr-w29.dts").read_text(encoding="utf-8")
common = (root / "dts/sm8250-huawei-mrr-w29-common.dtsi").read_text(encoding="utf-8")
bringup = (root / "dts/sm8250-huawei-mrr-w29-bringup.dts").read_text(encoding="utf-8")

errors = []
if '"huawei,mrr-w29"' not in board:
    errors.append("board DTS is missing huawei,mrr-w29 compatible")
if 'width = <1600>' not in common or 'height = <2560>' not in common or 'stride = <(1600 * 4)>' not in common:
    errors.append("documented ABL framebuffer geometry 1600x2560/6400 is missing")
if 'reg = <0x0 0x9c000000 0x0 0xfa0000>' not in common:
    errors.append("simple-framebuffer must cover 1600*2560*4 bytes at 0x9c000000")
if 'compatible = "huawei,mrr-w29-va"' not in board:
    errors.append("MRR-W29 VA board compatible is missing")
if "nt36532" in board.lower() or 'status = "disabled"' not in board:
    errors.append("unsupported guessed panel/touch nodes must remain disabled")
if 'qcom,board-id = <8304 0>' not in common:
    errors.append("Huawei MRR-W29 VA board id 8304 is missing")
if "xiaomi/pipa" in common:
    errors.append("DTS still references Xiaomi pipa firmware; use MRR-W29 firmware paths")
for node in ("&ufs_mem_hc", "&ufs_mem_phy", "&usb_1", "&usb_1_dwc3", "&uart6"):
    if node not in common:
        errors.append(f"required bring-up node {node} is missing")
for node in ("&adsp", "&cdsp", "&slpi", "&venus", "&camss", "&sound", "&mdss", "&display_panel", "&touchscreen"):
    if f"{node} {{" not in bringup:
        errors.append(f"bring-up DTS does not explicitly disable {node}")

if errors:
    for error in errors:
        print(f"error: {error}", file=sys.stderr)
    raise SystemExit(1)
print("DTS validation passed")
