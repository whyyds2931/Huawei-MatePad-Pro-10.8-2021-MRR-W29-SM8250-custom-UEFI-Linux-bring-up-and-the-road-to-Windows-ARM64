#!/usr/bin/env python3
"""Install the small MRR machine driver into a clean kernel work tree."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]
kernel = Path(sys.argv[1])
source = root / "linux/sound/soc/qcom/mrr-kona.c"
if not source.is_file():
    raise SystemExit(f"missing project MRR driver: {source}")

dst = kernel / "sound/soc/qcom/mrr-kona.c"
dst.write_bytes(source.read_bytes())

kconfig = kernel / "sound/soc/qcom/Kconfig"
text = kconfig.read_text()
if "config SND_SOC_MRR_KONA" not in text:
    anchor = "config SND_SOC_X1E80100\n"
    block = """config SND_SOC_MRR_KONA
	tristate \"Huawei MRR-W29 Kona audio machine driver\"
	depends on QCOM_APR && SOUNDWIRE
	depends on COMMON_CLK
	select SND_SOC_QDSP6
	select SND_SOC_QCOM_COMMON
	select SND_SOC_QCOM_SDW
	help
	  MRR-W29 machine parameters for the mainline Q6/ASoC transport.

"""
    if anchor not in text:
        raise SystemExit("MRR Kconfig insertion anchor not found")
    kconfig.write_text(text.replace(anchor, block + anchor, 1))

makefile = kernel / "sound/soc/qcom/Makefile"
text = makefile.read_text()
if "snd-soc-mrr-kona-y" not in text:
    text = text.replace("snd-soc-sm8250-y := sm8250.o\n",
                        "snd-soc-sm8250-y := sm8250.o\n"
                        "# Keep the shared helpers in the same loadable object.\n"
                        "snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o\n", 1)
elif "snd-soc-mrr-kona-y := mrr-kona.o\n" in text:
    text = text.replace("snd-soc-mrr-kona-y := mrr-kona.o\n",
                        "# Keep the shared helpers in the same loadable object.\n"
                        "snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o\n", 1)
if "obj-$(CONFIG_SND_SOC_MRR_KONA)" not in text:
    text = text.replace("obj-$(CONFIG_SND_SOC_SM8250) += snd-soc-sm8250.o\n",
                        "obj-$(CONFIG_SND_SOC_SM8250) += snd-soc-sm8250.o\n"
                        "obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o\n", 1)
makefile.write_text(text)
print(f"installed MRR machine driver in {kernel}")
