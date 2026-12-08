# 内置麦克风 mic4 实机验证（2026-11-25）

用户已确认内置麦克风录音回放“人声清楚，音量正常”。这是通过声学验证的
内置麦克风基线；v84 的非零 PCM 数据不能替代此项验证。

## 版本与文件

当前为 `dual-sync6-primary-audio1-sleepfix1-mic4`：mic1 内核将 MM1 播放和
MM2 录音拆成独立 DSP 会话；mic4 DT 让 audio-codec 的 pinctrl-1 使用
pinctrl-0，空闲时保持复位释放。本轮沿用已刷入的 mic4，完成用户空间修复，
没有再刷其他内核。原始输入为 `hw:0,1`，S16_LE/48 kHz/四槽。

完整镜像在 `C:\Users\聆语\matepad-mic4`。H 盘不足，未保存第二份完整镜像。
刷机脚本 `scripts/flash-mic4-reset-retention.ps1 -ConfirmFlash -Reboot`
校验候选及回滚镜像，仅刷 recovery/recovery_vbmeta，使用 reboot recovery。
普通 reboot 会进鸿蒙。

| 文件 | SHA256 |
|---|---|
| Image-mrr-w29 | `358a6bf36df674bccdd9e8537698d5811e1be249fae104bf3b19f5c1767c3fbc` |
| mic4-reset-retention.dtb | `ee1cdfdb172546a6a05afa95d3992bc4662d2097e32ea6c9948a41db6ff32956` |
| recovery-dual-sync6-primary-audio1-sleepfix1-mic4.img | `0b92bd0755d08334e36a9f3faec8168aaf0524e7f6a1286a34fb5a3bb86592ec` |
| recovery_vbmeta-dual-sync6-primary-audio1-sleepfix1-mic4-unlocked.img | `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58` |

## 修复及证据

- 前轮发现 codec 缓存与硬件不一致，例如 300e/3010 cache=29 live=20、
  3127 cache=c0 live=00。临时 regcache 同步可恢复声学响应。
  最终使用复位保持 DT 配合开机路由初始化：配置时临时保持 codec runtime PM
  为 on，明确重写 ADC 增益和输入选择，然后恢复 auto。不需要任何 mrr_mic_*
  诊断模块。这是本机兼容方案，不是通用 WCD938x PM 修复。
- 开机服务选择 INP3/INP6/INP5，TX SMIC 顺序 ADC0/ADC3/ADC1/ADC2，
  ADC=9（+13.5 dB）、TX_DEC=100（+16 dB）。按控制名称配置，不依赖 numid。
- 移除原始 ALSA 测试用禁用录音规则，固定桌面输入 S16_LE/48 kHz/四槽。
  原 Pro Audio 设置导致桌面录音 `snd_pcm_start: Broken pipe`，同时播放
  报 `Error queuing playback buffer -16`。关闭 capture auto-link，分离
  node.group，启用定时调度并设 1024 帧/8 周期后通过。
  此组设置整体经过验证，没有逐个消融，不能将根因只归于一个开关。
- 将 AUX0 映射成 MONO，默认源为 `mrr_microphone`，显示名
  **MatePad Internal Microphone**。原始输入四槽音量统一到 100%，解除
  AUX2/AUX3 原先的零音量。没有直接求和空间分离的麦克风。

源文件为 `config/desktop/mrr-microphone-route`、同目录 `.service`、
`config/wireplumber/91-mrr-microphone.conf` 和
`config/pipewire/91-mrr-microphone.conf`。

## 验证

| 检查 | 结果 | 日志 |
|---|---|---|
| 原始录音 | 四槽均有测试音响应 | `logs/mic-resume-acoustic.txt` |
| 桌面同时播放/录音 | 通过，294912 帧 | `logs/mic-pw-independent-test.txt` |
| Linux 重启后自动初始化、桌面录音 | 通过，327680 帧 | `logs/mic-reboot-health2.txt`、`logs/mic-reboot-desktop-tone.txt` |
| s2idle / RTC 唤醒 | 暂停 6.333 秒，success=1/fail=0；显示/扬声器恢复 | `logs/mic4-suspend-full.txt` |
| 唤醒后内置录音 | 两段测试音通过 | 同上 |
| 实际人声录音/回放 | 425984 帧、约 8.87 秒；用户确认清楚、音量正常 | `logs/mic-human-voice-replay.txt`、本聊天确认 |
| 最终空闲状态 | capture closed、codec auto/suspended，无临时 mic 模块 | `logs/mic4-final-health.txt` |

重启后的 boot ID 为 `28c134a8-0518-4103-9b53-f52153caa901`，待机前后相同。
测试脚本 `scripts/verify-mrr-microphone.py` 明确指定内置源，检查 440/880 Hz
的响应和先后顺序，不再仅检测非零样本。外部人声验证仍需人工确认。

范围：应用默认使用一个物理 ADC 槽。四槽虽均响应测试音，未逐个确认物理
麦克风位置/灵敏度，没有波束成形或回声消除。不宣称长期待机和所有应用均
已验证。蓝牙由用户此前确认，此轮明确测内置源。平板 RTC 日期错误，日志
内部日期不是此次实际操作日期；文档按聊天 Asia/Shanghai 日期记录。

## 备份与恢复

配置备份：`out/baselines/microphone-mic4/rootfs-config.tgz`。
SHA256：`efec006702914d3407b0677e173ee9b2bbb90701ab26c52f42dd47250c3d508d`。
设备端在 `/var/lib/mrr-baselines/microphone-mic4/`，另存 ALSA 参考快照与
待机日志。修改前备份为 `/var/lib/mrr-audio-backups/microphone.BerIV2`。

只刷 recovery 不会安装 rootfs 配置。恢复时先确认 mic4 镜像、备份已有同名
配置，然后将 tar 解到 `/`。将残留的
`/etc/wireplumber/wireplumber.conf.d/99-mrr-mic-test-disable.conf` 移入备份。

```sh
systemctl daemon-reload
systemctl enable --now mrr-microphone-route.service
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 systemctl --user restart pipewire pipewire-pulse wireplumber
# 音频节点出现后：
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 pactl set-source-volume alsa_input.platform-sound.pro-input-1 100%
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 pactl set-source-mute alsa_input.platform-sound.pro-input-1 0
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 pactl set-source-volume mrr_microphone 100%
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 pactl set-source-mute mrr_microphone 0
runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 pactl set-default-source mrr_microphone
```

回滚用户空间：禁用 mrr-microphone-route，移走两个新增的 91-mrr-microphone
配置、恢复备份，再重启用户音频服务。内核回滚目标为已有 sleepfix1 recovery，
脚本中校验其哈希；该旧基线没有已验证的内置麦克风。
