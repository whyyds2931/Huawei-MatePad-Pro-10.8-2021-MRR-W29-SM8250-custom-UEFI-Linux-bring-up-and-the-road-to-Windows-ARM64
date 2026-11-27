# MRR-W29 触控 / 调度 配置快照

> 记录时间：2026-11-27 14:16（GMT+8）
> 设备：MatePad（MRR-W29），Arch Linux + KDE Plasma（Wayland）
> 内核：`7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64`

---

## 1. 触摸（mrr_gt7382）

| 项 | 值 |
|---|---|
| 模块文件 | `/lib/modules/<kernel>/kernel/drivers/input/touchscreen/mrr_gt7382.ko` |
| vermagic | `7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64` |
| 当前模式 | **纯中断**（`interrupt input ready`，无 `/poll` 属性） |
| 中断号 | 257 = `msmgpio 39 Edge mrr_gt7382` |
| 中断线程 | `irq/257-mrr_gt7382`，PSR=0（CPU0），rtprio 50（pri 90） |
| 轮询方式 | 已移除；中断线程 drain 最多 8 帧/次 |
| i2c 总线 | `/i2c@a94000` `clock-frequency=0x61a80`（**400 kHz**，已刷 recovery 生效） |
| 采样率上限 | **120 Hz**（IC 硬上限，实测帧间隔 p50=8.34ms，绕过驱动抽干仍是 8.34ms） |
| 模块备份 | 同目录 `.bak-20ms`、`.bak-6ms`、`.bak-poll4ms`（轮询 4ms 版） |
| 中断版源码 | `.scratch/touch-rate/driver/`（本地），设备端 `/root/mrr_gt7382_irq.ko` |

触摸 i2c client 由 sysfs `new_device` 创建，无 of_node；中断是驱动内用
`gpio_device_find` + `gpio_device_get_desc` + `gpiod_to_irq` 手动抓到 GPIO 39 的。
TLMM 的 compatible 是 `qcom,sm8250-pinctrl`（不含 "tlmm" 字样，匹配时注意）。

---

## 2. CPU 频率与调度

| 项 | 值 |
|---|---|
| 驱动 | `qcom-cpufreq-hw` |
| governor | **schedutil**（三 cluster 全同） |
| rate_limit | 1000 us（1ms） |
| EAS | `sched_energy_aware=1` |
| autogroup | 1 |

三个 cluster：

| cluster | cpus | min | max | 主要停留频率 |
|---|---|---|---|---|
| policy0 | 0-3 | 300000 | 1804800 | 691200 |
| policy4 | 4-6 | 710400 | 2419200 | 710400 |
| policy7 | 7 | 844800 | 3187200 | 844800 |

冷却设备：cpufreq-cpu0/4/7 + devfreq-3d00000.gpu + ath11k_thermal（均 state=0，未触发限频）。

---

## 3. GPU（Adreno，devfreq）

| 项 | 值 |
|---|---|
| governor | `simple_ondemand`（内核默认） |
| upthreshold | 50（内核默认，已被 msm 在 `msm_devfreq_init()` 里写死） |
| downdifferential | 10（内核默认） |
| idle_clamp | N |
| polling_interval | 50 ms（内核默认，`msm_devfreq_profile.polling_ms`） |
| min / max | 305000000 / 670000000 |

频率表（Hz）：305M 400M 441.6M 490M 525M 587M 670M

**结论（2026-11-27 实测，推翻旧说法）**：旧的「upthreshold=25 过低导致振荡」不成立，
「305↔670 高频跳变」的来源是 `polling_interval=10ms` 与 msm 的唤醒升频机制共振——
`msm_devfreq_active()` 在 GPU 从空闲恢复时调 `msm_devfreq_boost(gpu, 2)`，把频率经
dev_pm_qos 拉到 2×，**保持时长恰好等于 `polling_ms`**；poll=10ms 时升频窗口和采样周期同长，
于是一个采样周期内完成 305→670→305，`trans_stat` 累计到两万多次跳变（约 29–117 次/秒）。
把 polling 恢复到内核默认 50ms 后：空载稳定 305MHz，满屏高负载（mpv gpu-hq + ewa_lanczossharp
全屏播放）98% 采样点稳在 670MHz，15 秒仅 6 次跳变、670MHz 驻留 17.4s、丢帧 7/450。
中间的 400/441.6/490MHz 档位在实际使用中是有用的（`trans_stat` 显示各档均有进出记录），
「只在两端跳」同样是 poll=10ms 造成的假象。

历史遗留的 `/etc/systemd/system/mrr-gpu-tuning.service`（开机写 poll=10 + up=25）已停用并归档为
`.disabled-bak`，现在完全走内核默认参数，重启后不会再回到振荡态。

---

## 4. KWin / 合成器

| 项 | 值 |
|---|---|
| 渲染后端 | kwin_wayland（PID 924） |
| 模糊 | `blurEnabled=true`，`BlurStrength=6`（此前从 9 调低） |
| 已启用效果数 | 8（含 krohnkite 平铺、kwin_gestures） |
| 动画 | `AnimationDurationFactor=0.2`（kdeglobals） |
| 图标 | Papirus-Dark |

KWin 空闲 CPU 占用约 4.5%，plasmashell 约 0.9%。

---

## 5. 温度（正常，未触发热限频）

cpu 33-34°C，gpu-top 30°C，battery 27.8°C。所有 cooling device state=0。

---

## 6. 历史关键改动备忘

- i2c 触摸总线 100k → 400k（刷 recovery，见 `.scratch/i2c400-v2/`）
- 触摸轮询 20ms → 6ms → 4ms → 纯中断（GPIO 39）
- GPU devfreq：曾改 polling 10ms + upthreshold 25（已撤销，2026-11-27 恢复内核默认 50ms/50/10，
  停用 `mrr-gpu-tuning.service`）
- kwinrc：`[Wayland] InputMethod=.../org.kde.plasma.keyboard.desktop`（虚拟键盘修复）
- kwinrc BlurStrength 9→6；kdeglobals AnimationDurationFactor 0.2
- 设备 IP 重启会变（173 → 174 → 123），先扫网段再连

---

## 7. 面板（Dock）自动隐藏（2026-11-27 23:31）

- 底部面板是 `[PlasmaViews][Panel 29]`（thickness 64，含 kickoff + icontasks），顶部状态栏是 `Panel 2`（thickness 44）。
- 改动：`~/.config/plasmashellrc` → `[PlasmaViews][Panel 29] panelVisibility: 0 → 1`
  （`PanelView::VisibilityMode`：0=AlwaysVisible / 1=AutoHide / 2=DodgeWindows / 3=WindowsGoBelow）。
- 生效方式：`systemctl --user stop plasma-plasmashell` → `kwriteconfig6` 写入 → `start`。
  直接在运行时用 `evaluateScript` 改 `hiding`/`visibilityMode` **无效**（`panels()` 返回的是
  Containment，不暴露 PanelView 的这两个属性，赋值后读回仍是 none）。
- 验证：`panels()` 变为 `2/top=none 29/bottom=autohide`；截图确认底部 Dock 已隐藏、顶部状态栏仍在；
  `panelVisibility=1` 在 plasmashell 重启后仍然持久。
- 回退：同一 key 改回 `0` 并重启 plasmashell。

## 8. Dock 自动隐藏的边缘触发（2026-11-27 23:45）

目标：用户觉得自动隐藏后"召唤不出来"，要求把触发区调宽。

### 8.1 机制（源码核实，KWin 6.8.3 / plasma-workspace master）

- 自动隐藏不是 plasmashell 自己判断鼠标位置：PanelView 调 `AutoHideScreenEdge::create(this)->activate()`，走 Wayland 协议 `kde_auto_hide_screen_edge_v1`；KWin 侧 `LayerShellV1Window::reserveScreenEdge()` 调 `screenEdges()->reserve(this, border)`，给这个面板窗口建一条 **client edge**。
- 指针路：`ScreenEdges::createEdgeForClient()` 里 `case ElectricBottom: y = screen.y()+screen.height()-1; height = 1;` —— 也就是**屏幕最底一行 1px**；`Edge::triggersFor()` 再要求 `cursorPos.y() == geometry.bottom()`，非最后一行直接 return false。→ 指针触发区物理宽度就是 1px，没有任何配置项。
- 触摸路：client edge 会注册 `SwipeDirection::Up` 的屏幕边缘手势（`Edge::activatesForTouchGesture()` 因 `m_client` 为真而返回 true）。手势起始带 = `Edge::setGeometry()` 里按 `cornerOffset()` 重算的厚度：`y = y + height - offset`（offset 固定 40）→ 底部一条 **40 逻辑像素** 的带。所以手指必须从屏幕最下沿 ~40px 内**向上划**；单点 tap 不会触发（tap 走的是面板 surface，而面板此时是 hidden 的）。
- `[ScreenEdges] TouchTarget`（默认 8）只作用于 KWin 自身动作边和四角（`createHorizontalEdge` / 四角），**对面板这条 client edge 不生效**。
- `cornerOffset` 在 `ScreenEdges` 构造函数里写死 `m_cornerOffset(40)`，kwinrc 无对应键（libkwin 里也搜不到 CornerOffset 字符串）。

### 8.2 本次改动（可回退）

`~/.config/kwinrc`（先备份 `kwinrc.bak-<时间戳>`）：

```
[Windows]
ElectricBorderDelay=0            # 默认 75(ms)：去掉"顶住边缘 75ms"的等待
ElectricBorderPushbackPixels=0   # 默认 1：不再把指针从边缘弹回 1px，且 pushback 为空时 directActivate=true，首个到达边缘的事件即触发
```

- 生效方式：KWin 用 KConfigWatcher 监听 kwinrc，写入即热生效，无需重启 kwin_wayland。
- 验证：`kreadconfig6 --file kwinrc --group Windows --key ElectricBorderDelay` → 0；`ElectricBorderPushbackPixels` → 0；`qdbus6 org.kde.KWin /KWin supportInformation` 正常；`panels()` 仍为 `2:top:44 29:bottom:64`（自动隐藏状态未变）。
- 影响面：`ElectricBorders`（桌面切换）本机未配置（`ElectricDisabled`），各边动作 `[ElectricBorders]` 段为空，因此这两个键只影响"到达边缘即触发"的手感，不会引入其他边缘动作误触。

### 8.3 想真正"更宽"的替代方案（未实施，供选择）

1. `panelVisibility=2`（DodgeWindows）：平时可见、被窗口遮挡才让位 —— 手指随时可点，代价是不再始终隐藏。
2. 常驻薄 Dock：`thickness 64 → 48`，`panelVisibility=0` —— 一直可点，代价是占用底部一条。
3. 改 KWin 源码把 `createEdgeForClient` 的 `height`/`cornerOffset` 放大后重编 —— 与本机"不刷机、改动最小"约束冲突，不推荐。
