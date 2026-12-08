# 2026-12-06 开机日志报错核对

用户提供的照片 `MVIMG_20261206_100300.jpg` 拍摄时间为 10:03，内容对应
quiet candidate 刷入前的启动（日志中的 APR 与 F2FS quota 错误均在 10:05
启动记录中出现）。

## 已确认修复

- `qcom,apr ... idr_alloc failed: -28` / `Failed to add apr ... svc`：
  QRTR 一次性 HELLO 已关闭，避免 DSP 服务表重播导致 APR 重复注册。
- `F2FS-fs ... Failed to enable quota tracking` / `Cannot turn on quotas`：
  Linux 侧 userdata 挂载已加入 `noquota`，当前启动不再探测 quota。

当前设备 COM30 实测（quiet candidate，10:34 启动）：上述四类字符串均为 0。

## 当前仍会看到但不构成启动失败的提示

- `AFE failed to vote (3)`：本次启动只出现 1 次；声卡已注册，三个音频服务
  active，直接 `hw:0,0` 播放成功，播放后计数仍为 1。它是启动早期一次性时序
  竞争，当前没有证据表明会导致音频不可用。
- `qcom-soundwire ... din/dout-ports mismatch`：设备实际 SoundWire 拓扑的
  端口编号与控制器报告采用不同基准，厂商 DTS 的 0/5、5/0 配置已验证可用。
  直接改成全 0 会破坏音频拓扑，因此保留。
- `DSI PLL(0) lock failed`：出现在面板 mode set 前的 probe 路径；随后桌面
  正常起屏，不能据此判断屏幕故障。该项与 APR、quota 修复无关，暂不混刷。

## 当前功能证据

```text
/proc/asound/cards: Huawei MatePad Pro 10.8 2021 (MRR-W29)
aplay -l: MultiMedia1 / MultiMedia3 / MultiMedia4
arecord -l: MultiMedia2
systemd: running, failed units: 0
mrr-radio-audio / mrr-audio-route / mrr-microphone-route: active
speaker-test -D hw:0,0: 成功
```

桌面 `default` 路由曾返回 `Host is down`，但硬件设备直连播放成功；这属于
PipeWire/WirePlumber 默认路由选择，和照片中的内核启动报错是两条独立问题。
