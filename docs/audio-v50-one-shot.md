# v50 MRR-W29 audio candidate

This candidate follows the Huawei MRR-W29 DTS and the tested SM8250 community
audio fixes in one built-in kernel image:

- four AW88261 codecs stay on the MRR I2C buses and are connected to
  `PRIMARY_TDM_RX_0`;
- the speaker backend is 48 kHz, four 32-bit slots, 6.144 MHz BCLK;
- Q6AFE passes TDM data-out, sync polarity and one-bit delay to the DSP;
- the Primary TDM group device is configured/enabled before the port starts;
- ADM routing accepts S32_LE;
- WCD938x/SoundWire playback and four-channel WCD capture remain in the card;
- QRTR, APR, ADSP/PAS, QDSP6, AFE, routing, WCD938x and SoundWire are built in
  (`=y`), so no runtime module dependency chain is needed.

The build passed DTS compilation and the configuration audit. The candidate
does not format userdata or restore the Android boot backup. The v50 patch is
constructed from the previously verified patch image with only its 64 MiB ESP
region replaced; the embedded stock boot and remaining regions are preserved.

After boot, collect:

```sh
cat /sys/class/remoteproc/remoteproc0/name
cat /sys/class/remoteproc/remoteproc0/state
cat /proc/asound/cards
cat /proc/asound/pcm
dmesg | grep -Ei 'remoteproc|qmi|adsp|q6|afe|tdm|aw882|wcd|sound'
```
