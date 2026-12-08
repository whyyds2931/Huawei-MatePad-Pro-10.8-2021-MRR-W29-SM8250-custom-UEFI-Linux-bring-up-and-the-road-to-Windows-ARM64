# MRR-W29 firmware staging

Firmware is not included in this repository. Extract it from the **same
MatePad Pro 10.8 MRR-W29 unit** and copy the files below into the rootfs
firmware directory used by Linux:

```text
qcom/sm8250/huawei/mrr-w29/adsp.mbn
qcom/sm8250/huawei/mrr-w29/cdsp.mbn
qcom/sm8250/huawei/mrr-w29/slpi.mbn
qcom/sm8250/huawei/mrr-w29/venus.mbn
qcom/sm8250/huawei/mrr-w29/a650_zap.mbn
novatek/nt36532_tianma.bin
awinic/aw88230_2113_mrr-w29.bin
```

The names are intentionally board-specific. Do not copy the Xiaomi `pipa`
blobs used by the reference DTS: they can make remoteproc or the audio codec
probe successfully while programming the wrong hardware. The `bringup` DTB
disables remoteproc, GPU, camera, and audio until these blobs have been
verified from a Huawei firmware dump.
