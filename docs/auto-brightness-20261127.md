# MRR-W29 自动亮度：现状、标定与实现（2026-11-27）

## 结论先说

**能用，但不是 KDE 原生的。** 硬件光感（SEE 里的 TCS3408，SUID `amsTCS37`）一直在工作，
`/run/mrr-ssc-gravity/lux` 每秒更新；缺的是上层：KDE Plasma 6.8.3 的 PowerDevil **没有**
环境光自动亮度功能，传感器也没注册成 IIO 设备，所以 `iio-sensor-proxy` 看不到它。
解决办法是自己做一个用户态守护进程，把 lux 映射成亮度，走 PowerDevil 的
`setBrightnessSilent()` 写入（和设置里的亮度滑块同一条通道）。

## 数据通路

```
TCS3408 (SLPI/SEE)
   └─ mrr-ssc-gravity (SSC client, /usr/local/bin, pid 810)
        └─ /run/mrr-ssc-gravity/lux        # 文本，1Hz，root:root 644
             └─ mrr-auto-brightness         # 新增，用户态
                  └─ D-Bus org.kde.Solid.PowerManagement
                       /org/kde/Solid/PowerManagement/Actions/BrightnessControl
                       setBrightnessSilent(int)
                            └─ powerdevil → sysfs backlight mrr_rt8555_diag
```

关键点：`setBrightnessSilent()` 而不是直接写 `/sys/class/backlight/*/brightness`。
前者让亮度滑块、OSD、省电策略都保持同步，也不会被 PowerDevil 回写覆盖。

## 为什么不走 iio-sensor-proxy

- `/sys/bus/iio/devices` 只有 3 个 PMIC ADC（`c440000.spmi:pmic@{0,2,4}:adc@3100`），没有光感通道；
- 传感器归 SLPI/SEE 所有，AP 侧 DTS 里没有 ALS 的 I2C 节点；
- `iio-sensor-proxy 3.9-1` 在跑，但 `net.hadess.SensorProxy` 里没有 light sensor。
- `powerdevil 6.8.3` 的 `.so` 里搜不到 `ambient` / `AmbientLight` / `lightSensor` 任何符号。

所以“系统自带自动亮度”这条路在 Plasma 6.8.3 上是不存在的，不是配置问题。

## 标定（2026-11-27 23:00 实测，2Hz 采样 679 个点）

| 场景 | 读数 |
|---|---|
| 手指完全按住光感孔 | 0.0 – 0.3 |
| 夜间室内（无强光） | 0.4 – 2.2 |
| 手机手电直照屏幕 | 100 – 217 |

- 最小值 0.100，最大值 217.000；
- 低端量化粗：0.1 lux 一档，噪声在 ±0.1~0.2 之间跳（0.1↔0.3 很常见）；
- 高端跨度大，说明“lux”量级基本可信，但低端分辨率差。

## 映射曲线

```
pct = PCT_REF + SLOPE * log10(lux / LUX_REF)      # 限制在 FLOOR..100
```

选这个形式而不是“归一化 + gamma”，是因为归一化在低端会被 0.1 lux 的量化放大成
几十个百分点（实测 0.9 lux → 66%，比手动设的 19% 亮一倍多）。

当前参数（`~/.config/mrr-auto-brightness.conf`）：

| 参数 | 值 | 含义 |
|---|---|---|
| `LUX_REF` | 1.0 | 参考点：标定时的环境读数 |
| `PCT_REF` | 19 | 参考点对应的亮度（= 用户标定时的手动亮度 1900/10000） |
| `SLOPE` | 20 | 每 10 倍光量增减 20 个百分点 |
| `FLOOR` | 6 | 最暗 6%，防止全黑 |
| `LUX_MIN` | 0.05 | 读数下限 |
| `ALPHA` | 0.15 | EMA 平滑（约 6 秒时间常数） |
| `MEDN` | 5 | 5 点中值滤波，杀掉单点尖刺 |
| `DEADBAND` | 8 | 目标变化 < 8 个百分点不动 |
| `SETTLE` | 6 | 连续 6 秒越界才真的写 |
| `OVERRIDE_PAUSE` | 60 | 检测到手动调亮度后暂停 60 秒 |

实际对应：0.2 lux → 6%（地板）、1 lux → 19%、10 lux → 39%、100 lux → 59%、200 lux → 65%。

## 实测结果

- 启动后 6 秒内从 1900 调到 2000（lux 1.2）；
- 手动把亮度拨到 1000：守护进程 1 秒内识别为“人工干预”，记
  `manual override cur=1000 ours=2100 -> pause 60s`，60 秒内不再动手；
- 暂停结束后按当时 lux（0.8）重新接管，落到 1700（17%）；
- 守护进程占用：CPU 0.7%、RSS 7.8 MB、每秒一次 D-Bus 读 + 每秒一次文件读。

## 文件与开关

| 位置 | 说明 |
|---|---|
| `~/.local/bin/mrr-auto-brightness` | 主脚本（bash，无外部依赖，除 qdbus6/awk） |
| `~/.config/mrr-auto-brightness.conf` | 参数，改完 `systemctl --user restart` 生效 |
| `~/.config/systemd/user/mrr-auto-brightness.service` | 用户级服务，`WantedBy=default.target` |

```bash
systemctl --user status  mrr-auto-brightness     # 看状态
journalctl --user -u mrr-auto-brightness -f     # 看实时日志（每次调都有一行）
systemctl --user stop    mrr-auto-brightness     # 临时停
systemctl --user disable --now mrr-auto-brightness  # 永久关
mrr-auto-brightness --dry-run                    # 只打印不改屏
```

## 已知限制 / 坑

1. **低端量化粗**：遮住时 0.0-0.3 之间跳，靠中值 + 死区压住；但“手遮一下”仍可能触发一次
   ~6-10 个百分点的下调，属正常。
2. **停下后会被接管**：手动调亮度只保证 60 秒不被覆盖，之后仍回到自动。想长期手动，
   先 `systemctl --user stop`。
3. **屏幕熄灭时照常计算**：daemon 不看 DPMS 状态，熄屏期间也会调亮度（无副作用，只是日志）。
4. **不要直接写 sysfs**：绕开 PowerDevil 会让 OSD/滑块与实际亮度不一致，而且下次
   PowerDevil 一写就回弹。
5. **标定依赖当次环境**：`PCT_REF` 是“标定时房间 + 手动亮度”的锚点；换房间觉得偏亮/偏暗，
   改 `PCT_REF` 或 `SLOPE` 即可，不用重新测。
6. **不是标准 lux**：数值和真实照度没有严格对应（传感器在玻璃下、有衰减），所以曲线按
   “相对变化”用，别当照度计读数。

## 追加：v2 → v3（23:20 修正，用户反馈"没用"）

v2 上线后确实有两个真问题，已修：

1. **误判"人工干预"导致冻结**。v2 每秒回读 `brightness()` 与上次写入值比较，差超过半档就
   判定"用户手动调了"并暂停 60 秒。但 PowerDevil 在写入后会有一段过渡/缩放状态
   （实测写入 4500、4 秒后读到 2794），于是被当成人工干预，23:13:55 起冻了两分钟：
   期间环境光从 1.7 涨到 84（约 50 倍），屏幕一直停在 23%——用户看到的就是"没用"。

2. **遮光后反应太慢**。v2 用 5 点中值 + EMA 0.15 + 连续 6 秒确认，遮住到变暗要 6–10 秒，
   手一盖一放（1–2 秒）根本触发不了。

v3 改动：

- **彻底去掉回读判断**，不再猜"是不是人工干预"；只在目标变化 ≥ 死区并持续若干秒时写一次，
  写完不回读，避免和 PowerDevil 的过渡态打架。
- **非对称滤波**：变暗用 `ALPHA_DOWN=0.5` + 中值窗口 3 + `SETTLE_DOWN=2`，遮住约 3 秒就下来；
  变亮用 `ALPHA_UP=0.12` + `SETTLE_UP=5`，避免开灯瞬间闪爆。
- 手动接管改为"下一次光变化才夺回"：用户拖滑块后不会被 60 秒后突然覆盖，等环境光真正
  变化（≥8 个百分点）才重新接管。

### v3 端到端实测（假 lux 文件，绕开物理遮挡）

| 假 lux | 结果 |
|---|---|
| 1.0 | 2200（22%） |
| 0.05 | 700（6%），约 3 秒到位 |
| 100 | 3400 → 继续升向 5900（变亮是渐进） |

同时验证了写入链路：`setBrightnessSilent 600` → sysfs `brightness 56 / actual 56`；
`10000` → sysfs `910`，即背光确实跟到 6% 和 100%。

### 要注意的界面差异

`setBrightnessSilent()` 不发 `brightnessChanged` 信号，所以**设置里的亮度滑块可能不跟着动**，
以屏幕实际亮度为准。想让它连滑块一起动就改成 `setBrightness`，代价是每次调整弹 OSD。

### 现在的参数

`ALPHA_UP=0.12`、`ALPHA_DOWN=0.50`、`MEDN=3`、`DEADBAND=8`、`SETTLE_UP=5`、`SETTLE_DOWN=2`，
已写入 `~/.config/mrr-auto-brightness.conf`。

## 开机自启（23:30 已启用）

### 服务定义

`~/.config/systemd/user/mrr-auto-brightness.service`：

```ini
[Unit]
Description=Ambient light auto brightness (MRR-W29)
After=plasma-kwin_wayland.service
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=%h/.local/bin/mrr-auto-brightness
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
```

- `WantedBy=default.target` + `systemctl --user enable`：用户管理器一建立会话（本机是 tty1
  自动登录）就把服务拉起，不需要手动开；
- `StartLimitIntervalSec=0`：崩了不会被 systemd 的启动频率限制锁死；
- `Restart=always` / `RestartSec=5`：任何退出（含 `kill -9`）5 秒后自动重来。

### 开机时序处理

守护进程启动时 PowerDevil 可能还没注册到 D-Bus。脚本里加了一段等待：最多 90 秒轮询
`brightness()`，拿到值再算起始百分比；超时只打一行 warning 继续跑（后续光变化照样会调）。

### 实测

- `systemctl --user is-enabled` → `enabled`，`is-active` → `active`；
- 手工 `kill -9` 主进程：journal 记录 `code=killed, status=9/KILL` → `Scheduled restart job` →
  5 秒后新 PID 起来，`is-active` 仍为 `active`，亮度继续跟随（1800，lux 1.2）；
- 服务随 `default.target` 进入依赖树（`list-dependencies default.target` 可见）。

### 说明

- 这是**用户级**服务，不是系统级：开机后要等用户会话（自动登录）才启动，比系统级晚几秒，
  但那时才有 D-Bus/PowerDevil，本来也只能这时候干活。
- 想让它连“登录前”就跑，需要 `loginctl enable-linger mrr`，但那种状态下没有图形会话，
  调亮度无意义，所以没做。
