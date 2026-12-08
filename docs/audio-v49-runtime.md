# v49 runtime audio result (2026-11-12)

v49 was flashed with the v38 Image as the boot baseline, the Kona-compatible
DTB, and an initramfs containing `snd-soc-mrr-kona.ko`. The tablet reached the
Xfce desktop; display, touch, GPU firmware, and the userdata fallback remained
available.

The manual probe failed before card registration because the initramfs did not
contain the ALSA/QDSP6/SoundWire dependency modules. The kernel reported
`Unknown symbol` for `qcom_snd_sdw_hw_free`, `qcom_snd_parse_of`,
`devm_snd_soc_register_card`, and the ASoC DAI helpers. `/proc/asound/cards`
was absent. This is a packaging dependency failure, not evidence that the
Kona TDM parameters are wrong.

The exact serial transcript is saved as `logs/v49-probe.txt`. Do not retry the
same module-only package. The next candidate must include the matching v38
ALSA core, ASoC core, APR, QDSP6, and SoundWire modules, with the machine
driver still loaded manually after the desktop starts.
