#!/usr/bin/env python3
"""Apply the MRR-W29 Primary-TDM audio backend to a kernel tree.

The upstream SM8250 machine driver defaults to an 8-slot, 12.288 MHz TDM
backend.  Huawei's MRR-W29 routes its four AW88261 amplifiers on Primary TDM
with four 32-bit slots at 6.144 MHz.  Keep this change as an idempotent source
transform so a clean kernel checkout can be rebuilt without hand editing it.
"""
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
path = root / "sound/soc/qcom/sm8250.c"
text = path.read_text()

if "MRR_PRI_TDM_BCLK_RATE" in text:
    print("already patched", path)
    raise SystemExit(0)

def replace(old: str, new: str) -> None:
    global text
    if old not in text:
        raise SystemExit(f"anchor not found in {path}: {old[:80]!r}")
    text = text.replace(old, new, 1)

replace(
    "#define TDM_BCLK_RATE\t\t12288000\n",
    "#define TDM_BCLK_RATE\t\t12288000\n"
    "#define MRR_PRI_TDM_BCLK_RATE\t6144000\n"
    "#define MRR_PRI_TDM_SLOTS\t4\n"
    "#define MRR_PRI_TDM_SLOT_WIDTH\t32\n",
)

replace(
    "\tchannels = params_channels(params);\n\tslots = 8;\n\tslot_width = 32;\n",
    "\tchannels = params_channels(params);\n"
    "\tslots = (cpu_dai->id == PRIMARY_TDM_RX_0) ? MRR_PRI_TDM_SLOTS : 8;\n"
    "\tslot_width = 32;\n",
)

replace(
    "\tif (substream->stream == SNDRV_PCM_STREAM_PLAYBACK) {\n\t  ret = snd_soc_dai_set_tdm_slot(cpu_dai, 0, 0x03,\n",
    "\tif (substream->stream == SNDRV_PCM_STREAM_PLAYBACK) {\n"
    "\t  ret = snd_soc_dai_set_tdm_slot(cpu_dai, 0,\n"
    "\t                  cpu_dai->id == PRIMARY_TDM_RX_0 ? 0x0f : 0x03,\n",
)

primary = re.compile(
    r"(case PRIMARY_TDM_RX_0:.*?\n\s*snd_soc_dai_set_sysclk\(cpu_dai,\n)"
    r"\s*Q6AFE_LPASS_CLK_ID_PRI_TDM_IBIT\s*,\n"
    r"(\s*)TDM_BCLK_RATE, SNDRV_PCM_STREAM_PLAYBACK\);",
    re.S,
)
text, count = primary.subn(
    r"\1\t\t\tQ6AFE_LPASS_CLK_ID_PRI_TDM_IBIT,\n\2MRR_PRI_TDM_BCLK_RATE, SNDRV_PCM_STREAM_PLAYBACK);",
    text,
    count=1,
)
if count != 1:
    raise SystemExit(f"Primary TDM CPU clock anchor not found in {path}")

primary_codec = re.compile(
    r"(case PRIMARY_TDM_RX_0:.*?for_each_rtd_codec_dais\(rtd, j, codec_dai\) \{\n"
    r"\s*ret = snd_soc_dai_set_fmt\(codec_dai, codec_dai_fmt\);\n"
    r"\s*snd_soc_dai_set_sysclk\(codec_dai, 0, )TDM_BCLK_RATE(, SNDRV_PCM_STREAM_PLAYBACK\);)",
    re.S,
)
text, count = primary_codec.subn(r"\1MRR_PRI_TDM_BCLK_RATE\2", text, count=1)
if count != 1:
    raise SystemExit(f"Primary TDM codec clock anchor not found in {path}")

replace(
    "\trate->min = rate->max = 48000;\n\tchannels->min = channels->max = 2;\n\tsnd_mask_set_format(fmt, SNDRV_PCM_FORMAT_S16_LE);\n",
    "\trate->min = rate->max = 48000;\n"
    "\tchannels->min = channels->max = 2;\n"
    "\tif (snd_soc_rtd_to_cpu(rtd, 0)->id == PRIMARY_TDM_RX_0) {\n"
    "\t\tchannels->min = channels->max = MRR_PRI_TDM_SLOTS;\n"
    "\t\tsnd_mask_none(fmt);\n"
    "\t\tsnd_mask_set_format(fmt, SNDRV_PCM_FORMAT_S32_LE);\n"
    "\t} else if (snd_soc_rtd_to_cpu(rtd, 0)->id == TX_CODEC_DMA_TX_3) {\n"
    "\t\tchannels->min = channels->max = 4;\n"
    "\t\tsnd_mask_set_format(fmt, SNDRV_PCM_FORMAT_S16_LE);\n"
    "\t} else {\n"
    "\t\tsnd_mask_set_format(fmt, SNDRV_PCM_FORMAT_S16_LE);\n"
    "\t}\n",
)

path.write_text(text)
print("patched", path)
