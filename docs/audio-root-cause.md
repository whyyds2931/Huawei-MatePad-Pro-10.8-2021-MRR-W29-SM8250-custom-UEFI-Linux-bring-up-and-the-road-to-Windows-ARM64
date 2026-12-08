# MRR-W29 音频失败根因（2026-11-12）

## 结论

v43-v48 的修复方向有误。测试包把主线的 `qcom,sm8250-sndcard`、
`q6afe` 和 WCD938x/SoundWire 图拼到 MRR-W29 的设备树上，再用超时兼容补丁
忽略 DSP 的拒绝。MRR-W29 的开源设备树实际使用厂商的
`qcom,kona-asoc-snd` 机驱动和 `techpack/audio` 协议。两套机驱动的 DAI 列表、
TDM 端口、时钟和 SoundWire 路由不是同一套 ABI。

因此：

* v44 的 ADSP-only 包能进入桌面，只证明 ADSP 固件、PIL carveout 和 APR 握手
  可以独立工作；它没有证明 WCD938x 或麦克风链路可用。
* v45-v48 的 `AFE set params failed -110`、SoundWire interface-clock 超时和
  handover 报错是拓扑/协议不匹配的结果。把 `-ETIMEDOUT` 改成“继续”只会让
  声卡在半初始化状态下继续，不能生成可用的 ALSA card。
* v48 的黑屏发生在图形桌面启动前。它把 `CONFIG_SND_SOC_*`、WCD938x、
  SoundWire 和主线 machine driver 全部设为内建，音频 probe 卡住后 initramfs
  无法进入 Xfce。这与 v38 的稳定桌面基线相符，和 GPU 拖影、userdata 无关。

## 可复现证据

### 厂商树

`out/opensource/Code_Opensource/kernel/arch/arm64/boot/dts/vendor/qcom/kona-audio.dtsi`
在 `&q6core` 下创建：

* `kona_snd: sound { compatible = "qcom,kona-asoc-snd"; }`；
* 完整的 `asoc-platform`、`asoc-cpu` 和 `asoc-cpu-names` 列表；
* `dai_pri_tdm_rx_0`/`dai_pri_tdm_tx_0` 等厂商 DAI；
* `lpass_audio_hw_vote` 时钟。

MRR 覆盖文件
`out/opensource/Code_Opensource/kernel/arch/arm64/boot/dts/vendor/qcom/kona/MRR/W29_VA/huawei-audio.dtsi`
又明确设置：

* primary TDM RX/TX 时钟为 `6144000`；
* `qcom,tdm-max-slots = <4>`；
* 五路模拟麦克风、DMIC/VA 路由和 Huawei SmartPA 节点。

### 当前主线树

`dts/sm8250-huawei-mrr-w29-common.dtsi` 使用：

* `compatible = "qcom,sm8250-sndcard"`；
* 仅注册少量 `q6afedai` DAI（包括 tertiary TDM 和 codec DMA）；
* 主线 `linux/sound/soc/qcom/sm8250.c` 的 TDM 固定为 8 slots、32-bit，
  BCLK 为 `12288000`；
* 主线 `linux/sound/soc/qcom/qdsp6/q6afe.c` 的消息结构和时钟流程。

这与厂商的 `techpack/audio/asoc/kona.c`、
`techpack/audio/asoc/msm-dai-q6-v2.c`、`techpack/audio/dsp/q6afe.c` 不同。
厂商 `q6afe.c` 还带有版本探测、V9 参数、port media type 和额外的 LPASS
共享时钟流程，不能通过几个超时补丁等价替代。

## 正确的修复边界

后续音频工作应分成两个阶段：

1. 先保持 v38 的图形和 userdata fallback，只做离线移植：将厂商
   `kona-asoc-snd` 的最小机驱动、`msm-dai-q6-v2` TDM/codec-DMA 路径和需要的
   q6afe 消息结构移植到当前内核，先让它编译并在 QEMU/静态 DT 检查中通过。
2. 只在出现明确的 `/proc/asound/cards`、APR service、SoundWire slave 和
   capture PCM 证据后，制作单独的硬件候选。候选必须默认把音频设为模块或
   可关闭，音频 probe 失败不能阻塞显示桌面。

在完成这两个阶段前，不再刷写新的 WCD938x/SoundWire 包，也不再添加只吞掉
`-ETIMEDOUT` 的补丁。当前设备处于 Fastboot，未执行恢复或新的写入。
