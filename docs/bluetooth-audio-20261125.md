# 蓝牙音频恢复记录（2026-11-25）

## 结论与实际修改

当前 sleepfix1 / Primary audio 基线支持用户态 BlueZ + PipeWire A2DP 音频。
本次连接的设备为“爱凌猫”，地址 `2D:AA:85:00:C5:B1`。
初始已连接且 AAC 输出存在，但默认输出仍是此前扬声器修复设定的
`mrr_speakers`。切换默认输出后用户确认“听到了，声音正常”。

通过桌面用户 mrr 的 Pulse 接口执行：

```sh
export XDG_RUNTIME_DIR=/run/user/1001
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus
pactl set-default-sink bluez_output.2D_AA_85_00_C5_B1.1
pactl set-card-profile bluez_card.2D_AA_85_00_C5_B1 a2dp-sink
```

以上命令应以 mrr 执行。WirePlumber 自动保存默认输出至
`/home/mrr/.local/state/wireplumber/default-nodes`：

```ini
[default-nodes]
default.configured.audio.sink=bluez_output.2D_AA_85_00_C5_B1.1
default.configured.audio.sink.0=mrr_speakers
```

未改内核、DT、驱动、AAC 编码器或音量增益；未刷机。
扬声器 filter-chain 的播放端仍固定到原始 TDM sink，不跟随蓝牙默认输出。
无需套用历史 SLIMBUS7 DSP offload 实验包；该路径不是本次用户态 A2DP 的前提。

## 验证

- 显式指定蓝牙输出播放 6 秒测试音：sink RUNNING，MediaTransport1 State=active，
  paplay 返回 0，用户确认耳机声音正常。见 `logs/bt-route-test.txt`。
- 主动断开耳机后默认输出回到 `mrr_speakers`；重新连接后默认恢复蓝牙。
  见 `logs/bt-reconnect-test.txt`。
- 重启 WirePlumber 后默认输出设置保留。此次服务重启使耳机仅恢复了
  HFP/mSBC 单声道 16 kHz，A2DP profiles 暂时缺失；完整断开/重连后恢复。
  不把中间那次播放当作 AAC 验证。见 `logs/bt-persist-test.txt`、
  `logs/bt-restart-profile.txt`、`logs/bt-after-service-reconnect.txt`。
- 最终不指定播放设备的 `paplay` 自动路由到蓝牙：AAC、S16LE、48 kHz、
  双声道、RUNNING、transport active、返回 0。平板扬声器与原始 ALSA sink
  均 SUSPENDED。见 `logs/bt-final-test.txt`。

服务重启后的 A2DP 重新协商问题此次通过重连恢复，没有部署常驻自动重连服务。
若后续维护重启音频服务造成只剩通话模式，先完整断开/重连耳机，再检查 profiles。
未测试整机冷启动、蓝牙跨 s2idle 或长时间连续播放；不能据此声称这些场景已验证。
不同耳机和用户手动指定其他默认输出后的行为也未测试。

## 备份与后续维护

- 修改前设备备份：`/var/lib/mrr-baselines/pre-bluetooth-audio-20261125/`
  （原默认输出、cards/sinks JSON、配置与 WirePlumber state）。
- 修改后设备备份：`/var/lib/mrr-baselines/bluetooth-audio-20261125/rootfs-config.tgz`。
- 本地同一备份：`out/baselines/bluetooth-audio-20261125/rootfs-config.tgz`。
- SHA256：`ac684437273a620066c1ded7c9088cbd964479846ba6858a34cee6318a8babd5`。

`scripts/install-mrr-stereo.sh` 会显式把默认输出设回平板扬声器。
若重新运行该安装器，需要按用户所选耳机再次选择默认输出；不能误判成蓝牙驱动损坏。
恢复平板默认输出只需以 mrr 执行 `pactl set-default-sink mrr_speakers`。
