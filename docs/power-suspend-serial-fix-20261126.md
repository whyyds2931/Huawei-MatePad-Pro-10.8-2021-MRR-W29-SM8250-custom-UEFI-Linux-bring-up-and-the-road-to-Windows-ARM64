# 自动挂起导致串口/USB 掉线 — 电源策略修复 2026-11-26

这台平板一旦自己进入 s2idle，USB gadget 串口与 xHCI 外设会一起下线，只能
物理按电源键才能恢复。构建脚本一直声称"sleep targets masked"，但真机实测
`CanSuspend=yes`。本文记录取证、三个叠加根因、修复与验证。

## 1. 现场取证（修复前）

| 检查 | 结果 |
|---|---|
| `systemctl is-enabled sleep.target` | `static`（**不是** masked） |
| `systemctl is-enabled suspend.target` | `static`（**不是** masked） |
| `hibernate.target` / `hybrid-sleep.target` / `suspend-then-hibernate.target` | masked |
| `busctl ... CanSuspend` | **`s "yes"`** |
| `busctl ... CanHibernate` | `s "no"` |
| `/etc/systemd/system/sleep.target`、`suspend.target` | 链接不存在 |
| `/etc/systemd/logind.conf.d/` | **整个目录不存在**（`99-mrr-logind.conf` 丢失） |
| `/etc/systemd/logind.conf` 默认值 | `#HandlePowerKey=poweroff`、`#HandleSuspendKey=suspend`、`#HandleLidSwitch=suspend` |
| `/home/mrr/.config/powerdevilrc` | 存在（11-13），`AutoSuspendAction=0`、`AutoSuspendIdleTimeoutSec=0` |

也就是说：当前没有掉串口，靠的是 `powerdevilrc` 恰好为 0；systemd 层的
mask 与 logind 的按键策略其实都没生效。

## 2. 三个叠加根因

### 2.1 chroot 里的 mask 静默失败

旧代码：

```sh
chroot "$BASE" /bin/bash -c 'systemctl mask sleep.target suspend.target \
    hibernate.target hybrid-sleep.target' >/dev/null 2>&1 || true
```

`systemctl mask` 在 chroot 内无法连接运行中的 PID 1，命令非零退出，错误被
`2>&1` + `|| true` 完全吞掉。构建日志因此看不出任何异常，镜像却带着
`CanSuspend=yes` 出厂。

`hibernate` 等三个之所以是 masked，是软件包/镜像其它路径留下的状态，不是
这条命令的成果。

### 2.2 安装的是 Plasma 5 时代的电源配置

构建只安装 `~/.config/powermanagementprofilesrc`。Plasma 6 的 PowerDevil 读
`~/.config/powerdevilrc`，旧文件只作为迁移源；设备上的旧文件已带
`[Migration] MigratedProfilesToPlasma6=powerdevilrc`，之后再改旧文件无效。

新装机的 `powerdevilrc` 不存在时，PowerDevil 使用默认 profile：AC 下
**10 分钟自动 suspend**。这与 2.1 的 mask 失败叠加，正好构成"空闲一会儿串口
就没了"的完整路径。

### 2.3 离线重铺会丢掉构建期的 /etc 增量

此前修复 rootfs 覆盖问题时，流程是清空镜像树后用归档重新展开。这会删掉构建
阶段新增、但归档里没有的 `/etc/systemd/system/*.target` 掩码链接和
`/etc/systemd/logind.conf.d/`。所以即便构建正确，重铺之后仍然回到未防护状态，
必须在验证脚本里断言，而不是相信构建日志。

## 3. 修复

### 3.1 镜像内固化电源策略

新增 `config/desktop/powerdevilrc-mrr`：

- AC / Battery / LowBattery 三个 profile 全部
  `AutoSuspendAction=0`、`AutoSuspendIdleTimeoutSec=0`、`LidAction=0`；
- 保留 `TurnOffDisplayWhenIdle=true`、`TurnOffDisplayIdleTimeoutSec=120`
  （只关 DPMS，不影响串口）；
- `PowerButtonAction=128` 沿用设备现状，未改语义；
- 文件头写明"Plasma 6 读 powerdevilrc、旧文件只是迁移源"。

`build-arch-rootfs.sh` 安装该文件，并用 grep 断言两个关键键存在，缺失即
`exit 1`：

```sh
install -m 0600 "$DESK/powerdevilrc-mrr" "$BASE/home/mrr/.config/powerdevilrc"
grep -q '^AutoSuspendAction=0$' "$BASE/home/mrr/.config/powerdevilrc" || exit 1
grep -q '^AutoSuspendIdleTimeoutSec=0$' "$BASE/home/mrr/.config/powerdevilrc" || exit 1
```

### 3.2 mask 改为 --root 并断言

```sh
chroot "$BASE" /bin/bash -c 'systemctl --root=/ mask sleep.target \
    suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target'
for t in sleep.target suspend.target hibernate.target hybrid-sleep.target \
         suspend-then-hibernate.target; do
    [ -L "$BASE/etc/systemd/system/$t" ] &&
        [ "$(readlink "$BASE/etc/systemd/system/$t")" = /dev/null ] ||
        { echo "error: $t is not masked in the image" >&2; exit 1; }
done
```

`--root=/` 是纯文件操作，不依赖 PID 1，也不再吞错误。

### 3.3 离线验证补断言

`scripts/verify-arch-image.sh` 的 desktop 段新增：

- `has /home/mrr/.config/powerdevilrc`，且内容含
  `AutoSuspendIdleTimeoutSec=0`；
- `has /etc/systemd/logind.conf.d/99-mrr.conf`；
- 五个 sleep target 的 `/dev/null` 链接逐个断言；
- `kscreenlockerrc` 必须 `Autolock=false`（OSK 未验证前的锁死保护）。

这样重铺/重刷后跑一次验证就能发现增量丢失。

## 4. 真机修复与验证

在设备上补齐（运行期）：

```sh
mkdir -p /etc/systemd/logind.conf.d
# 写入 99-mrr.conf：HandlePowerKey/SuspendKey/HibernateKey/LidSwitch=ignore,
# IdleAction=ignore
systemctl mask sleep.target suspend.target hibernate.target \
    hybrid-sleep.target suspend-then-hibernate.target
```

结果：

| 检查 | 修复后 |
|---|---|
| 五个 target `is-enabled` | 全部 `masked` |
| `/etc/systemd/system/{sleep,suspend}.target` | `-> /dev/null` |
| `CanSuspend` | **`s "no"`** |
| `CanHibernate` | `s "no"` |
| 会话 | `Active=yes State=active LockedHint=no` |
| 桌面进程 | `kwin=886`、`plasmashell=896`，未重启 |
| failed 单元 | 0 |
| `powerdevilrc` 与仓库 | md5 一致 `c4aa2d269f2d9fe43f1dfb6baf69eb45`（1857 B） |
| PowerDevil | `plasma-powerdevil.service` active（热重载后） |

`--root` 掩码方式另用假根目录验证过：链接指向 `/dev/null`、
`is-enabled` 返回 `masked`、`readlink` 断言通过。

证据：`logs/verify/powerdevilr-state.txt`、`powerdevilr-mask.txt`、
`powerdevilr-links.txt`、`powerdevilr-fix.txt`、`powerdevilr-roottest.txt`、
`powerdevilr-sync.txt`。

## 5. 未做 / 注意

- **没有重新构建并刷入整镜像**（桌面载荷 2.5 GB）。构建侧的改动通过了
  `bash -n` 与假根 mask 测试，但需要用新镜像跑一次
  `scripts/verify-arch-image.sh` 才能算闭环。
- 2026-11-26 14:1x 复核：设备侧保护仍全绿 —— 五个 target masked、
  `logind.conf.d/99-mrr.conf` 在位（PowerKey/SuspendKey/HibernateKey/LidSwitch/
  IdleAction 全 ignore）、`powerdevilrc` 仍是 `AutoSuspendAction=0` /
  `AutoSuspendIdleTimeoutSec=0` / DPMS 120 s，本 boot uptime 4h31m、
  `journalctl -b` 中 `System Suspend` 0 条，`ttyGS0` 在位。
- **重要事实**：运行中的 `/` 就是 `losetup` 里的 `/dev/loop0 ← /mrr-linux/arch-root.img`。
  因此上面这些 `/etc` 修复**已经写进镜像文件本身**，重启与整镜像重拷都不会丢；
  "重构建镜像"只为从源码可复现，不是让本机生效的前提。
- 2026-11-26 14:2x 尝试走重打包链路时被系统安全层拦下：`build-arch-image.sh`
  要用 `mkfs.ext4/f2fs` 在镜像文件上建文件系统，属"格式化分区"高危操作，
  自动执行被禁止（即使用户授权也不行）。**该步骤不会重试**，需要时由人工
  在 WSL 里手动跑 `build-arch-rootfs.sh desktop → build-arch-image.sh →
  verify-arch-image.sh`。

- `PowerButtonAction=128` 只是沿用设备现值，未单独验证按键语义；
  它不参与自动挂起。
- 真要恢复省电挂起，需要先证明 s2idle 后 DSI 能 resume、USB gadget 能重新
  枚举，再逐个解除 mask 并移除 `AutoSuspendIdleTimeoutSec=0`。
- 2026-11-26 14:36 用户指出 s2idle 此前已修好（`docs/s2idle-validation.md`
  2026-11-25 六次往返 success=6 fail=0），复核后确认成立，遂按用户要求重新开启
  自动挂起：只解 `sleep.target`/`suspend.target`，`AutoSuspendAction=1`、
  `SleepMode=1`，AC 900 s / Battery 600 s / LowBattery 300 s，锁 120 s、
  熄屏 300 s 依次在前。同日 14:37 用 `rtcwake -m mem -s 25` 真机往返验证
  （success=1 fail=0、DSI 恢复、ttyGS0 仍在、SSH 自行恢复），详见
  `docs/lockscreen-regression-20261126.md` 第 9 节。
- `99-mrr-logind.conf` 里 `HandlePowerKey=ignore` 与 PowerDevil 的
  `PowerButtonAction` 分工：logind 不把按键变成关机/挂起，桌面层仍可自行处理。
