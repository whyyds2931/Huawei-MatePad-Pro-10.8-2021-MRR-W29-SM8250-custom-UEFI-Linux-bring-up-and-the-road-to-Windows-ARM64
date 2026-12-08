# SMP2P13 音频停止推进现场与恢复 — 2026-11-26

用户报告声音再次失效；暂缓屏幕键盘工作，键盘配置未修改。
内核仍为 mic4-smp2p13 #31，本轮未刷机或重启 DSP。

## 故障现场

- SLPI / ADSP 均 running，systemd 无 failed 单元。
- PipeWire 播放节点显示 RUNNING，格式 S16_LE / 48000 Hz / 4 声道。
- 连续采样 ALSA 状态：hw_ptr=466559、appl_ptr=466560、delay=1，
  时间戳固定在 594.373512474，播放已停止推进。
- 大量 libcanberra 提示音流排队；不是单纯静音或默认输出丢失。
- 播放节点 api.alsa.disable-tsched=true，period-size=960，period-num=3。
- 驱动 q6asm_dai_pointer 按 DSP 完成的 period 返回位置，并减一帧；
  软件状态与 DSP running 不能证明音频仍在推进。

证据：logs/audio-loss-smp2p13-initial.txt、audio-loss-smp2p13-clock.txt、
audio-loss-smp2p13-pw-dump.txt、audio-loss-smp2p13-nodes.json。

## 恢复与配置修正

先保留现场，再单独重启用户 pipewire / pipewire-pulse / wireplumber，
硬件指针恢复推进，paplay 正常结束。没有修改 SLPI 或功放寄存器。

在 config/wireplumber/90-mrr-pcm-format.conf 与设备对应文件增加：

```
api.alsa.disable-tsched = false
api.alsa.period-size = 960
api.alsa.period-num = 8
```

目的是为 batch 指针设备保留定时调度，并增加缓冲余量。PipeWire 实际
协商到 period-size=480、period-num=8，S16LE 格式保持。
备份：/var/lib/mrr-audio-backups/smp2p13-timer-20261126/90-mrr-pcm-format.conf。
回退可还原该文件并重启上述三个用户音频服务。

## 验证与限制

- 修改前，重启音频服务后 9 轮短音/录音监测/空闲测试及 250 ms 调度暂停
  测试也通过。因此该测试没有复现原始缺陷，不能证明改动消除了唯一根因。
- 修改后，同样 9 轮生命周期测试及 250 ms 调度暂停测试通过，播放指针继续推进。
- 用户明确确认：“测试音和应用都正常”。
- 四声道/静音软件复查两次未通过：第一次静音时存在信号；第二次出现
  AUX0/1 额外信号与静音信号。检测期间存在系统提示音等活动音频，无法把
  原始 monitor 混音归因于测试流。不能将这两轮标记为四声道/静音验证成功。
- 本次为恢复音频并部署有依据的调度缓解配置，长期防复发尚未验证。

测试脚本：scripts/check-mrr-audio-lifecycle.py、check-mrr-audio-underrun.py。
日志：logs/audio-lifecycle-before.txt、audio-underrun-before.txt、
audio-timer-recovery-tests.txt、audio-timer-stereo.txt、
audio-timer-stereo-recheck.txt、audio-timer-active-streams.txt。
