# v76 static capture-route candidate

## Finding

On the running v75 kernel, setting the existing ALSA control
`MultiMedia1 Mixer TX_CODEC_DMA_TX_3` (numid 708) to `1` changes PCM open from
`-EINVAL` to success and makes the DAPM mixer path visible. A real capture still
fails at `HW_PARAMS=-22`; the SoundWire resume recovery is not the remaining
open-stream blocker.

The v76 source candidate therefore adds one machine-card DAPM route:

```c
{ "MultiMedia1 Capture", NULL, "TX_CODEC_DMA_TX_3" },
```

It appends this route to the DT-parsed routes and preserves all existing codec
routes. No DTS, SoundWire, codec, AFE, userdata, boot, or patch partition is
changed.

## Build evidence

- `mrr-kona.o` compiled successfully with the existing arm64 v75 config.
- Full Image build succeeded in the WSL ext4 build tree.
- Kernel SHA256: `8c920cca40cc8a82ae9351d9a29eb41c6a5d566d94db66670ad17b33dd2a34f3`
- Compressed kernel SHA256: `ec8b95b63b19490aef50999d5554166e87ee5d36d9e5341d04623df7379d473e`
- Recovery SHA256: `e157ee0db04e1024c800377a6e80961993d0aa897f33483546cc6768bb62f950`
- Recovery-vbmeta SHA256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`

The v76 recovery package is built and hash-verified, but has not been flashed.
After flashing, the first criterion is that `pcm-cap-raw cap 2` reaches
`HW_PARAMS`/`PREPARE` without `-22`; only then should actual sample data be
evaluated.
