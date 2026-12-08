# v92 扬声器字节偏移修复记录

日期：2026-11-18（Asia/Shanghai）

## 结论

麦克风和扬声器可以共存。麦克风仍由 WCD938x/SoundWire 的
`TX_CODEC_DMA_TX_3` backend 提供；扬声器由四颗 AW882xx SmartPA 经
`PRIMARY_TDM_RX_0`（AFE `0x9000`）提供。v92 没有改麦克风 DAI、DPCM 路由、
SmartPA 数量或 DT 的 capture link。

v91 的 DSP 拒绝发生在 `AFE_PARAM_ID_TDM_CONFIG`，早于 slot mapping 和
`DEVICE_START`。原厂 W29 techpack 的 `kona.c` 将 Primary RX0 的四个通道写成
帧内字节偏移 `{0, 4, 8, 12}`；当前主线驱动之前错误地把 slot 编号
`{0, 1, 2, 3}` 当成了字节偏移。v92 只修正这一字段。

## 源码改动

- `linux/sound/soc/qcom/mrr-kona.c:27`
  - `tdm_slot_offset[4]` 改为 `{0, 4, 8, 12}`。
  - 既有 Primary/Tertiary 四通道、S32、`0x0f` 配置保留。
- `linux/sound/soc/qcom/qdsp6/q6afe.c:1340,1470,1792,1802,1840`
  - 增加 TDM group config/enable、完整 TDM payload、slot mapping、
    `DEVICE_START` 返回值日志。
  - 没有改变协议字段或发送顺序。
- `scripts/package-v92-speaker-byte-map.sh`
  - 使用现有增量构建目录，生成包含匹配 q6afe/q6afe-dai/ALSA/QDSP6/
    SoundWire 模块闭包的 v92 initramfs。
  - 机器模块改为只含 `mrr-kona.o` 的瘦模块，避免与单独加载的
    `snd-soc-qcom-common`/`snd-soc-qcom-sdw` 重复导出符号。
  - 增加 QRTR、Q6V5/PAS、sysmon 和 pil-info 模块，并在加载 Q6 音频模块前
    启动 `remoteproc0`。

## 构建验证

- `q6afe.o`、`q6afe-dai.o`、`mrr-kona.o` 增量编译通过。
- `Image` 链接通过。
- 外部瘦版 `snd-soc-mrr-kona.ko` 使用同一 v90 `Module.symvers` 严格
  modpost 通过，且不再导出 `qcom_snd_*`/LPASS 符号；运行时依赖由
  `snd-soc-qcom-common`、`snd-soc-qcom-sdw` 和 offload-utils 提供。
- q6afe/q6afe-dai 单目标 modpost 需要完整内核模块构建上下文；在当前
  Kbuild 的 single-module 目标中会报告 APR/Q6DSP/ASoC 符号未解析，虽然这些
  符号均存在于同一输出目录的 `Module.symvers`。因此该项标为“构建上下文
  限制”，没有用 `KBUILD_MODPOST_WARN=1` 隐藏 mrr-kona 的真实依赖错误。

## v92 产物

目录：`out/v92-speaker-byte-map/`

- `recovery-v92-speaker-byte-map.img`
- `recovery_vbmeta-v92-speaker-byte-map-unlocked.img`
- `Image-mrr-w29`
- `snd-soc-mrr-kona.ko`
- `sm8250-huawei-mrr-w29-gpu-audio-capture-primary-speaker-v91.dtb`
- `work/initramfs-v92.img`
- `SHA256SUMS`

FIT 静态检查确认 kernel、ramdisk、DTB 三个镜像有效；DTB 仍只有一个
Primary speaker link，capture 仍为 `TX_CODEC_DMA_TX_3`。

## 设备验证方式与当前结果

v92 已刷入并启动过。旧包首次测试暴露机器模块重复导出，瘦模块已修复；
随后确认最小 initramfs 缺少 ADSP remoteproc/QRTR 闭包，已补入最终包。
在线手动启动 remoteproc 后固件达到 `running`，但旧加载脚本没有自动启动，
因此尚未得到声卡卡片。最终包已把该启动动作固化；设备再次进入 fastboot 后
核对 `SHA256SUMS`，刷入 recovery 与 recovery_vbmeta，再执行：

```sh
load-v90-audio
RUN_PROBE=1 PROBE=/bin/pcm-prepare-v90 prepare-v90-primary
```

应重点采集 `TDM payload`、`TDM group cfg ret`、`TDM group enable ret`、
`TDM config ret`、`TDM slot mapping ret` 和 `TDM DEVICE_START ret`。若
`TDM config ret=0`，说明本轮字节偏移修复通过了 v91 的第一阻塞点；麦克风链路
应继续保持 `TX_CODEC_DMA_TX_3`。

## 最新刷入记录

- 时间：2026-11-18 13:32:19 +08:00
- 设备：UDT6R21714000933
- `recovery-v92-speaker-byte-map.img`：SHA256 `67fa735c01ce2f6ce71c3a40d30bf09fe29a26552e494e42af4ccc77e617374e`，fastboot flash 返回 `OKAY`
- `recovery_vbmeta-v92-speaker-byte-map-unlocked.img`：SHA256 `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`，fastboot flash 返回 `OKAY`
- `fastboot reboot` 返回 `OKAY`
- 重启后首次主机检查时尚未枚举 ADB/Fastboot，等待设备完成启动；未执行重复轮询。
