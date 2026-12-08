# SDDM / VT 会话冲突修复 — 2026-11-26

卡屏问题（KWin `Atomic commit failed: EACCESS`、应用报 `There are no outputs`）
的根因落到 SDDM 0.21 的座位管理上，处理方式是让这台机器不再使用显示管理器。
本文记录证据链、改动、实测结果和仍然未知的部分。

## 1. 事故证据链

历史启动 `3f61ff723dba47b699d48f23031147a1`，09:34:42：

| 时间 | 事件 |
|---|---|
| 09:01:32 | sddm 自动登录 mrr，session 1 建立在 tty1，`Session started true` |
| 09:33:46 | 锁屏 `kscreenlocker_greet` 在跑（屏幕已锁） |
| 09:34:42 | **同一个 sddm 进程（pid 802）再次 `Adding new display...` → `Using VT 1`** |
| 09:34:42 | logind 新建 greeter 会话 `c1`；KWin（已有会话，pid 898）`Atomic commit failed: EACCESS` |
| 09:34:43 | `sddm-helper[4498]: Failed to take control of "/dev/tty1" ("mrr"): Operation not permitted` |
| 09:34:43 | `Greeter stopped. SDDM::Auth::HELPER_TTY_ERROR`，随后移除该 display |

同窗口内核日志 353 行全部是 SLPI `Handover signaled` 噪声，**没有任何 drm/DSI
连接器热插拔记录**，所以这次不是面板掉线引起的。

会话 1 在这段时间**从未结束**：logind 没有 `Session 1 logged out`，`session-1.scope`
持续 active。也就是说第二个 greeter 是被无端创建出来的，而不是正常的重新登录。

## 2. 根因（SDDM 0.21.0 源码）

`src/daemon/SeatManager.cpp`：

```cpp
void SeatManager::logindSeatAdded(const QString &name, const QDBusObjectPath &objectPath) {
    auto logindSeat = new LogindSeat(name, objectPath);
    connect(logindSeat, &LogindSeat::canGraphicalChanged, this, [=]() {
        if (logindSeat->canGraphical()) {
            createSeat(logindSeat->name());     // 没有重复检查
        } else {
            removeSeat(logindSeat->name());
        }
    });
    ...
}

void SeatManager::createSeat(const QString &name) {
    Seat *seat = new Seat(name, this);          // 构造函数直接 createDisplay()
    m_seats.insert(name, seat);                 // QMap::insert 静默覆盖旧对象
    emit seatCreated(name);
}
```

`Seat::Seat()` 的第一件事就是 `createDisplay(...)`，而 `createDisplay()` 在第一行
打印 `Adding new display...`。所以 seat0 的 `CanGraphical` 只要出现一次 true 边沿，
SDDM 就会在已有会话的 VT 上重建一个 Seat 并起 greeter。

`QMap::insert` 覆盖同名 key 时并不析构旧 Seat，旧 Seat 仍持有原 Display，SDDM 的
座位状态从此和现实脱节——这也解释了后面 `displayStopped()` 路径上没有再出现
`Removing display`。

补充一点：`Display` 的 `fetchAvailableVt()` 本来会用 logind 的 `ListSessions()`
判断 `tty1` 是否被占用。事故那次它选中了 VT 1，说明这次同步 D-Bus 调用没有拿到
（或没有及时拿到）session 1，单纯"把 greeter 钉到别的 VT"并不能兜住这个场景。

## 3. 处理方案：不使用显示管理器

这台平板永远自动登录，greeter 没有任何实际用途；而只要 SDDM 在跑，"第二个会话
所有者"这条路径就一直存在。因此改为：

- `getty@tty1` 自动登录 `mrr`（agetty 的 PAM 会话给出 seat0 上的 user 会话，
  正是 libseat/KWin 取得 DRM master 所需要的）；
- `/home/mrr/.bash_profile` 调用 `/usr/local/bin/mrr-start-plasma` 启动 Plasma；
- `sddm.service` 保持安装但 **masked**，配置 `/etc/sddm.conf.d/10-mrr.conf` 保留
  作参考；
- `mrr-desktop-mode enable/disable` 继续控制 `graphical.target`/`multi-user.target`，
  `mrr-start-plasma` 只在默认 target 是 graphical 时才启动桌面，保持原有"桌面要
  先通过 Weston 闸门"的语义。

`mrr-start-plasma` 的守卫条件（任一不满足就保持普通 shell）：

1. uid 必须是 1001（mrr），root 与嵌套 shell 不启动；
2. 当前 tty 必须是 `/dev/tty1`，SSH 与串口保持纯 shell；
3. `systemctl get-default` 必须是 `graphical.target`；
4. `/run/mrr-desktop-hold` 存在时不启动（人工落到 shell 的开关）。

另外会清理上一会话残留的合成器：`kwin_wayland` 退出后由
`kwin_wayland_wrapper` 重新拉起，所以必须先杀 wrapper，再杀 `kwin_wayland`，
否则新会话拿不到 DRM，表现为 `no outputs`。两者都用命令行匹配（内核 comm 截断
到 15 字符，`pkill -x kwin_wayland_wrapper` 匹配不到）。

`mrr-weston --gate` 的座位交接不受影响：它默认用 **tty2**（`MRR_GATE_TTY`），
按需起一个 root autologin 的 getty，跑完就删掉 drop-in，与本机的 tty1 自动登录
互不干扰。

## 4. 实测

改动后在真机（内核 #31）上：

| 检查 | 结果 |
|---|---|
| 冷启动会话 | `session 1 mrr class=user seat=seat0 tty=tty1 state=active` |
| 显示管理器进程 | `sddm` 计数 0；`systemctl start sddm` 返回 `Unit sddm.service is masked` |
| 桌面进程 | `kwin_wayland` + wrapper + `plasmashell` 各就位 |
| 输出 | `kscreen-doctor`: `DSI-1 enabled connected 1600x2560@60`，Scale 2 |
| 会话环境 | `XDG_SESSION_TYPE=wayland`、`XDG_SEAT=seat0`、`XDG_VTNR=1` |
| 本 boot 内 `Atomic commit failed` / `no outputs` / `HELPER_TTY` | **0** 次 |
| failed 单元 | 0 |
| 崩溃自愈 | `loginctl terminate-session` 后 getty 重启、自动登录、新会话重新拿到 DSI-1 输出 |

证据：`logs/verify/vt-incident-window.txt`、`vt-incident-sddm.txt`、
`vt-incident-logind.txt`、`nodm-boot2.txt`、`nodm-crash-recover.txt`、
`nodm-status2.txt`。

## 5. 明确没有验证的部分

- **没有按需复现过原始缺陷**：触发 `CanGraphical` 上升沿的具体 udev 事件没有
  定位（事故那次只有一个 `drm change` 事件，内核侧没有对应打印）。本次是消除
  整类冲突，而不是修好那个触发器。
- **锁屏已回归（2026-11-26 补测）**：手动锁定、`loginctl` 锁定与解锁、冷启动后
  空闲不自动锁均已实测通过，锁定期间 KWin/plasmashell pid 不变，原事故标记全程
  为 0。真实密码认证与锁屏 OSK 仍未验证，详见
  [lockscreen regression](lockscreen-regression-20261126.md)。
- **DPMS / 亮度**：关屏与唤醒路径可用（`TurnOffDisplayIdleTimeoutSec=120`，
  锁屏关闭时仍会关屏），锁屏与关屏存在 120 s 同刻竞态，见上文档第 6 节。
- 触摸、键盘、鼠标本轮未做物理验证。
- 没有给 SDDM 打补丁（需要在 aarch64 chroot 里重编译 Qt 依赖），上游
  `createSeat()` 缺重复检查的问题依然存在于软件包中，只是本机不再启动它。

## 6. 回退

```sh
systemctl unmask sddm.service
systemctl enable sddm.service
rm -f /etc/systemd/system/getty@tty1.service.d/autologin.conf
systemctl daemon-reload
```

之后重启即回到 SDDM 自动登录。`/home/mrr/.bash_profile` 只调用
`mrr-start-plasma`，在 SDDM 会话里 `tty` 不是 tty1，会自动失效，可以保留。

## 7. 相关文件

- `config/desktop/mrr-start-plasma`（新增，装到 `/usr/local/bin`）
- `config/desktop/bash_profile-mrr`（新增，装到 `/home/mrr/.bash_profile`）
- `config/desktop/getty-tty1-autologin.conf`（新增，装到
  `/etc/systemd/system/getty@tty1.service.d/autologin.conf`）
- `config/desktop/mrr-desktop-mode`（status 改为报告自动登录与图形会话，
  enable 改为启用 getty@tty1 并 mask sddm）
- `scripts/build-arch-rootfs.sh`（desktop 阶段改为 mask sddm 并安装上述文件，
  带 mask 断言）
