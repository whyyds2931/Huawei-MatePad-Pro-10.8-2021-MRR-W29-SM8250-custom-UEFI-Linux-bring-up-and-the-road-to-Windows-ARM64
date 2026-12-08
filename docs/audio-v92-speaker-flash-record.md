# Audio v92 speaker package and flash record

- Time: 2026-11-18 14:35:17 +08:00
- Device: Huawei MatePad Pro MRR-W29, fastboot serial `UDT6R21714000933`, product `kona`
- Package: `out/v92-speaker-byte-map/recovery-v92-speaker-byte-map.img`
- Recovery SHA-256: `a4a138cf2dff4b768d7e1332e671d35c26aaae395a8ff823e148202f9f382efa`
- Recovery vbmeta SHA-256: `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- DTB SHA-256: `1b997e13b72cfa80f8cf64123d5dd6947414ba305abb91dcc13232a21b3841cc`

## Static checks

- FIT contains the rebuilt DTB (133784 bytes) and its hash matches the standalone DTB.
- Exactly one `speaker-dai-link` is present; its CPU DAI is Primary TDM RX (`0x18`).
- WCD938x, RX/TX SoundWire, RX/TX/VA macro nodes are `status = "okay"`.
- WCD Playback and WCD Capture links remain present; capture stays on `TX_CODEC_DMA_TX_3`.
- Initramfs contains matching q6afe/q6afe-dai, WCD938x/SoundWire, LPASS macro, AW882xx, and machine modules.
- v89 rollback files remain in `out/dualboot-mrr-w29-v89-tdm-backend/`.

## Flash result

`recovery` and `recovery_vbmeta` were written successfully with fastboot. Boot, userdata, and other partitions were not touched. The device was left in fastboot; no reboot was issued.

Strict full-tree modpost remains a separate limitation: the targeted audio modules were built, but the old incremental tree lacks a complete symbol closure for a clean strict-modpost pass. The package was not treated as proof of a clean full-tree modpost.