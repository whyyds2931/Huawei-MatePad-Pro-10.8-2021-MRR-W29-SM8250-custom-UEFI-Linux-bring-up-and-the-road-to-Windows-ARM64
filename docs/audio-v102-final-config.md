# MRR-W29 v102 音频最终配置与回归记录

日期：2026-11-18（Asia/Shanghai）

## 结论

扬声器修复没有破坏麦克风线路。v102 重启后重新加载音频模块，在干净的 DSP 状态下完成了四通道 WCD938x 采集；扬声器 Playback 也已通过 AFE、TDM、SmartPA 启动和 PCM 播放验证。

## 麦克风回归验证

- PCM：`/dev/snd/pcmC0D0c`（MultiMedia1 Capture）
- 路由：`MultiMedia1 Mixer TX_CODEC_DMA_TX_3`
- 本次运行时 control：numid `686`，测试前置 `1`，测试后恢复 `0`
- 采集参数：48 kHz、4 channels、`S16_LE`
- ALSA：`HW_PARAMS=0`、`PREPARE=0`、`START=0`
- 读取：`786432` bytes（2 秒）
- 非零采样：`290006`
- 四路峰值：`38, 6, 36, 492`
- 设备日志确认 WCD938x 已绑定，驱动报告 `defaulted four-channel WCD938x capture route`

测试日志：[v102-microphone-check-20261118.txt](../logs/v102-microphone-check-20261118.txt)

## 扬声器最终运行配置

- CPU DAI：`PRIMARY_TDM_RX_0`
- AFE Port：`0x9000`
- TDM Group：`0x9100`
- 采样率：48000 Hz
- 通道：4
- bit width：32
- slots：4
- slot width：32
- RX mask：`0x0f`
- channel map：`0,4,8,12`
- data format：0
- sync mode/source：2/1
- data delay：1
- AFE group config、TDM config、slot mapping、`DEVICE_START`：全部返回 0
- 四颗 AW882xx SmartPA：全部 `start success`

ACF 修复后的哈希为 `23c0a05148ea5d63c3df3a24d12c3686fadd1d97069fe3afa8f50261152c124a`。

扬声器日志：[v102-final-playback.txt](../logs/v102-final-playback.txt)

## 最终构建产物

| 文件 | SHA-256 |
|---|---|
| `recovery-v102-speaker-fixed.img` | `b96c64df406b81caa738647342ac943215047a7f1b3daa7d32e162f148bc80b8` |
| `recovery_vbmeta-v102-speaker-fixed-unlocked.img` | `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58` |
| `snd-soc-aw882xx.ko` | `1cb7342b2308b6b66fdfa3d147d28191287043766962116a1fb6af2d9d234a30` |

v89 回滚包未修改。当前设备验证采用重启后的 v90 模块、ACF 和 Primary TDM 配置；没有在本轮覆盖 v89 文件，也没有修改麦克风 DAI、DPCM 路由或 TX 参数。
