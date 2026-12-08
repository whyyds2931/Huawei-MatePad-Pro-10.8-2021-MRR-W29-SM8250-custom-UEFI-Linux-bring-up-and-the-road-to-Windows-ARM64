# 锁屏回归测试 — 2026-11-26

在移除 SDDM（见 [SDDM/VT conflict fix](sddm-vt-conflict-fix-20261126.md)）之后，
锁屏是最后一个未回归的图形链路。本文记录锁定/解锁的实测方法、结果，以及
测试中发现的配置漂移和一处计时竞态。

## 1. 结论摘要

| 项目 | 结果 |
|---|---|
| 手动锁定（会话内 D-Bus `Lock`） | **通过**，greeter 起来，`LockedHint=yes` |
| 手动解锁（`loginctl unlock-session`） | **通过**，greeter 退出，`LockedHint=no` |
| 锁定期间合成器 | KWin 与 plasmashell **pid 不变**，无重建 |
| 锁定期间输出 | `DSI-1 connected`、DPMS 状态正常，无 `no outputs` |
| 原事故标记 | 本轮全部为 **0**：`Atomic commit failed` / `Adding new display` / `Using VT` / `HELPER_TTY` |
| failed 单元 | 0 |
| 冷启动后自动锁屏 | 按仓库策略 `Autolock=false`，空闲 195 s **不锁**（符合预期） |
| 空闲关屏 | PowerDevil 在 `TurnOffDisplayIdleTimeoutSec=120` 时关屏，工作正常 |

## 2. 正确的触发方式（踩坑记录）

`org.kde.screensaver` 只是 **D-Bus 服务名**，不是接口名。接口在 `/ScreenSaver`
对象上是 `org.freedesktop.ScreenSaver`：

```sh
# 锁定（可用）
dbus-send --session --dest=org.freedesktop.ScreenSaver /ScreenSaver \
    org.freedesktop.ScreenSaver.Lock

# 状态
dbus-send --session --dest=org.freedesktop.ScreenSaver /ScreenSaver \
    org.freedesktop.ScreenSaver.GetActive
```

发到 `org.kde.screensaver` 接口会得到：

```
kwin_wayland: Could not find slot KScreenSaverAdaptor::SetActive
Error: No such method 'SetActive' in interface 'org.kde.screensaver'
```

KWin 6.8.3 的 `KScreenSaverAdaptor` 没有实现 `SetActive` 槽，因此**不要**
用 `SetActive` 锁屏或解锁。`Lock` 正常，解锁走 logind 信号：

```sh
loginctl lock-session 1      # 同样能锁（ksmserver 监听 logind Lock）
loginctl unlock-session 1    # 解锁：greeter 退出，LockedHint=no
```

会话环境（root 下代 mrr 调用）：

```sh
R="runuser -u mrr -- env XDG_RUNTIME_DIR=/run/user/1001 \
   DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1001/bus"
```

## 3. 实测时间线（boot 内的前一轮会话）

| 时间 | 事件 | 结果 |
|---|---|---|
| 09:33:16 | 手动 `Lock`（greeter 2910） | `LockedHint=yes`，kwin 891 不变 |
| 09:34:06 | `loginctl unlock-session 1` | greeter 退出，`LockedHint=no` |
| 09:36:02 | 空闲 116 s，PowerDevil 关屏 | **未锁**，面板 `disable: no DCS` |
| 09:40:49 | `loginctl lock-session 1`（greeter 3995） | `LockedHint=yes` |
| 09:43:23 | 自动锁屏触发（greeter 4354） | 解锁后约 110 s 锁定，稳定 |
| 09:44:22 | 锁后约 59 s 关屏 | 锁定状态保持 |

锁定保持期间 `greet=1`、`kwin`/`plasmashell` pid 不变；解锁后同样不变。

## 4. 发现的配置漂移

仓库模板 `config/desktop/kscreenlockerrc-mrr` 是：

```ini
[Daemon]
Autolock=false
LockOnResume=false
```

注释写明：锁屏密码框依赖可用的屏幕键盘（OSK），在 OSK 验证前不自动锁，
否则平板可能把自己锁死（只剩串口可救）。

**设备上的实际文件**却是 11-13 留下的：

```ini
[Daemon]
Autolock=true
LockOnResume=true
Timeout=2
```

这就是 09:36 与 09:43 两次空闲行为不一致的原因：谁先到 120 s 不确定。

已处理：设备文件恢复为仓库策略，旧文件备份为
`/home/mrr/.config/kscreenlockerrc.device-20261126`。该配置在下次会话生效，
本轮已用冷启动验证（见第 5 节）。

## 5. 冷启动复验

冷启动后（内核 #31）：

- 会话 `1 mrr seat0 tty1 active`，`sddm` 计数 0，`kwin` 886 / `plasmashell` 896；
- `kscreen-doctor`：`DSI-1 enabled connected 1600x2560@60`，Scale 2；
- 空闲 195 s 采样 13 次：`locked=no greet=0` 全程成立（`Autolock=false` 生效）；
- 同段 PowerDevil 在 ~120 s 关屏（设计如此，锁屏保持关闭）；
- 空闲结束后手动 `Lock`：greeter 起来，保持 20 s 稳定；
- `loginctl unlock-session 1`：greeter 退出，KWin/plasmashell pid 不变；
- 本 boot `Atomic commit failed` / `no outputs` / `HELPER_TTY` / `Adding new display`
  计数 **0**，failed 0。

证据：`logs/verify/lock-final.txt`、`lock-postboot.txt`、`lock-cycle2.txt`、
`lock-autolock2.txt`、`lock-2241.txt`、`lock-restore.txt`、`lock-wake.txt`。

## 6. 未验证 / 风险

1. **真实密码解锁没有实测**。mrr 的密码是 yescrypt 哈希，手上没有明文，
   本轮解锁走 logind 信号。锁屏界面的 PAM 认证路径只观察到
   `PamAuthenticators: Authenticator changed to Regular`，没有提交过密码。
2. **锁屏 OSK 未验证**。触摸/虚拟键盘是这台平板唯一的输入手段，
   `kwin_wayland: Input method is trying to show itself but without a context`
   说明输入法链路不完整。在 OSK 可用之前，`Autolock=false` 是必要的保护。
3. **锁屏与关屏存在 120 s 竞态**。`kscreenlockerrc` 的 `Timeout=2`（分钟）与
   PowerDevil `TurnOffDisplayIdleTimeoutSec=120`（秒）同刻，先关屏时可能不锁
   （09:36:02 的观测）。若以后要开启自动锁屏，应把锁屏提前（如 60 s），或把
   关屏推后（如 300 s），不要保留两个相等超时。
4. **远程解锁不点亮屏幕**。解锁只改变会话状态，DPMS 仍为 Off；恢复显示需要
   `kscreen-doctor --dpms on` 或物理输入。测试脚本末尾已用前者点亮。
5. **构建侧电源配置已补齐（2026-11-26 同日修复）**。Plasma 6 的 PowerDevil 使用
   `~/.config/powerdevilrc`，而构建脚本原先只安装旧格式
   `powermanagementprofilesrc`；设备上旧文件被
   `MigratedProfilesToPlasma6=powerdevilrc` 取代，导致自动挂起/关屏策略不可控。
   现已新增 `config/desktop/powerdevilrc-mrr`、修正 sleep target 的 mask 方式并
   在离线验证脚本里加断言，详见
   [power/suspend serial fix](power-suspend-serial-fix-20261126.md)。

## 7. 相关文件

- `config/desktop/kscreenlockerrc-mrr`（未改动，仍为 `Autolock=false`；设备侧 2026-11-26 14:2x
  按用户要求临时改为 `Autolock=true Timeout=120`，见第 8 节）

## 8. 自动锁屏启用 + 超时错开（2026-11-26 14:2x）

用户要求"自动熄屏、自动休眠都打开，并把间隔错开"。实际处置：

- **熄屏**（DPMS）原本就开：三档 profile 均 `TurnOffDisplayWhenIdle=true`，
  超时由 120 s 改为 **300 s**（`powerdevilrc` 三处同步改）。
- **自动锁屏**开启：`kscreenlockerrc [Daemon] Autolock=true Timeout=120`，
  即 **锁 2 min → 熄屏 5 min**，彻底避开此前"锁与熄屏同为 2 min 同刻、先关屏
  可能不锁"的竞态；`LockBeforeTurnOffDisplay=true` 保留作双保险。
- **自动休眠**：14:2x 先按原策略保持关闭；14:36 用户指出"s2idle 此前已修好"，
  复核 `docs/s2idle-validation.md`（2026-11-25 六次 RTC 往返 success=6 fail=0、
  显示/音频恢复、电源键唤醒经用户确认）后确认用户记忆正确，遂改为**开启**，
  见第 9 节。
- 实测：`loginctl lock-session 1` → `LockedHint=yes`，截图确认锁屏画面；
  `loginctl unlock-session 1` → `LockedHint=no`，桌面恢复、kwin 883 未重启、
  powerdevil 重载后 active。OSK 包在位（`plasma-keyboard 6.8.3`、
  `qt6-virtualkeyboard 6.12.0`），但真实密码输入未做物理验证。
- 备份：`/home/mrr/power-backup-20261126/{powerdevilrc,kscreenlockerrc}.bak`。

## 9. 自动休眠重新开启 + 真机往返验证（2026-11-26 14:36–14:38）

### 9.1 枚举值先查源码，不猜

PowerDevil 的 `AutoSuspendAction` 不是独立枚举，而是复用
`PowerButtonAction`（`daemon/powerdevilenums.h`）：`NoAction=0, Sleep=1,
Hibernate=2, Shutdown=8, LockScreen=32, TurnOffScreen=64, ToggleScreenOnOff=128`。
`SleepMode`：`SuspendToRam=1, HybridSuspend=2, SuspendThenHibernate=3`。
默认值来自 `ProfileDefaults::defaultAutoSuspendAction`（= `Sleep`），
移动设备 `AutoSuspendIdleTimeoutSec` 默认 AC 900 s / Battery 300 s。

### 9.2 落地配置（三档全部开启，超时按档位错开）

| 档位 | 锁屏 | 熄屏(DPMS) | 自动挂起 |
|---|---:|---:|---:|
| AC | 120 s | 300 s | **900 s** |
| Battery | 120 s | 300 s | **600 s** |
| LowBattery | 120 s | 300 s | **300 s** |

`AutoSuspendAction=1`、`SleepMode=1`；`kscreenlockerrc` 增加 `LockOnResume=true`。
systemd 侧只解除 `sleep.target`/`suspend.target` 两个 mask（其余三个仍 masked），
`/etc/systemd/sleep.conf.d/90-mrr-s2idle.conf` 保持
`AllowSuspend=yes / MemorySleepMode=s2idle / AllowHibernation=no`。
`loginctl show-session 1`：`Remote=no、Active=yes、Seat=seat0`，
即 PowerDevil 走 polkit 的 active-local 允许分支（SSH 调用会返回 `challenge`，属预期）。

### 9.3 真机往返（先锁屏再挂起，25 s RTC 唤醒）

```
PM: suspend entry (s2idle)   14:37:13
PM: suspend exit            14:37:40
suspend_stats: success=1 fail=0
boot_id 未变（05447a62-…，非重启）
ttyGS0 仍在；kwin_wayland 2 进程；LockedHint=yes
```

唤醒后背光仍是 `actual_brightness=0 / bl_power=4` —— 这是**锁屏态
`TurnOffDisplayIdleTimeoutWhenLockedSec=60` 到点关屏**，不是 resume 失败：
`kscreen-doctor --dpms on` 后立即回到 165 / bl_power=0，DSI-1 输出
`1600x2560@60 enabled`，截图显示锁屏时钟已更新到 2:38（说明 KWin 在 resume 后
正常出帧）。解锁后 SSH 全程可用，WiFi 亦自行恢复。

**结论**：s2idle 往返在本内核（`mic4-smp2p13` #31）上依然成立；"掉串口"只是
自动挂起的后果之一（挂起时 gadget 控制台断开），不是 resume 缺陷。

### 9.4 仍需注意

- 挂起后**无法远程唤醒**：没有 WoWLAN/RTC 定时唤醒策略，只能按电源键；
  `PowerButtonAction=128（ToggleScreenOnOff）` 会直接把屏点亮。
- s2idle 下触摸不唤醒（GT7382 仍是 20 ms 轮询，无手势唤醒路径）。
- 数据落位：`/home/mrr/suspend-test-result.txt`；截图
  `.scratch/{locked,after-suspend,final-desk}.png`。
- 设备：`/home/mrr/.config/kscreenlockerrc`（已恢复）
- 设备备份：`/home/mrr/.config/kscreenlockerrc.device-20261126`
- 测试脚本：`.scratch/lk3-lock.sh`、`lk4-lock2.sh`、`lk6-unlock.sh`、
  `lk12-sample.sh`、`lk15-idle-lock.sh`、`lk16-wake.sh`
