# 构建侧漂移固化 — 2026-11-27

镜像产物停在 11-19/11-20，而 11-26 与 11-27 两天的改动全部只存在于设备
（`192.168.1.123`）上。直接重刷会让这些改动回退。本文记录把设备实况固化
进构建链的过程与依据。

## 1. 漂移清单（固化前）

| 只在设备上 | 重刷后的后果 |
|---|---|
| `/etc/udev/rules.d/99-mrr-backlight.rules`（`SUBSYSTEM=="backlight"` chmod 666） | 亮度滑块回弹复发（powerdevil 退回 KAuth helper，缓存值不更新） |
| `mrr-backlight-perms.service` | 开机后 sysfs 亮度节点仍是 644 |
| 触摸中断驱动（vermagic `7.2.0-g9814fb2a88ea-dirty`） | 构建把模块装进 `7.2.0+/`，`modprobe`/`mrr-load-touch` 用 `$(uname -r)` 找不到 → 无触摸 |
| `mrr-touch.service` + `/usr/local/libexec/mrr-load-touch` | i2c 客户端不会创建，触摸不绑定 |
| 包：`papirus-icon-theme`、`darkly`、`wl-clipboard`、`slurp`、`imagemagick`、`tesseract` | 主题与 OCR 工具全丢 |
| Plasma 配置：`kdeglobals`、`plasmarc`、`plasmashellrc`、`plasma-appletsrc`、`konsolerc`、`dolphinrc`、`spectaclerc` | 桌面回到默认外观与默认布局 |
| 主题资源：`Ant-Dark`、`LichDark.colors`、Konsole profile、壁纸 | 面板半透明/毛玻璃失效，图标与配色回退 |
| `kwinrc` 的调优值（`BlurStrength=6`、Darkly 装饰、`Xwayland Scale=2`） | 模糊回到 9 级，明显更吃 GPU |

## 2. 固化方式

### 2.1 配置文件

新增/更新 `config/desktop/`：

- `99-mrr-backlight.rules`、`mrr-backlight-perms.service`
- `mrr-touch.service`、`mrr-load-touch`
- `kdeglobals-mrr`、`plasmarc-mrr`、`plasmashellrc-mrr`、`plasma-appletsrc-mrr`、
  `konsolerc-mrr`、`dolphinrc-mrr`、`spectaclerc-mrr`
- `kwinrc-mrr`：用设备实况重写，去掉按活动 ID 生成的 `[Tiling]` 运行时段
- `kscreenlockerrc-xdg`：系统级 `/etc/xdg/kscreenlockerrc`，`Autolock=false`

资源目录 `config/desktop/assets/`：`desktoptheme/Ant-Dark`（361 KiB）、
`color-schemes/LichDark.colors`、`konsole/*.profile`、`wallpapers/{shibuya,catppuccin-touch}`。

`dolphinrc` 里设备上的个人历史路径（`DirHistory`）已剔除；`spectaclerc` 的
OCR 语言从设备残留的 `afr` 改为 `eng`，与构建安装的 `tesseract-data-eng` 对应。

### 2.2 构建脚本的两处真实缺陷

1. **模块安装目录写死 `7.2.0+`**。`modprobe` 与 `mrr-load-touch` 都用
   `$(uname -r)`，而 recovery FIT 启动的内核是 `7.2.0-g9814fb2a88ea-dirty`，
   所以模块被装进了内核根本不会查的目录。构建日志显示"已安装"，设备上却没有
   触摸——之前靠手工拷贝掩盖。现改为每个模块按自身 `vermagic` 决定目标目录，
   `MRR_MODULE_RELEASES`（默认 `7.2.0+ 7.2.0-g9814fb2a88ea-dirty`）之外的
   构建直接跳过并打印原因；构建结束断言 boot release 目录下存在触摸模块。

2. **禁用服务的做法在 chroot 里无效**。`systemctl enable`（不带 `--root=`）
   在 chroot 里连不上 PID 1，与 11-26 修掉的 `mask` 是同一类问题。现改为
   `systemctl --root=/ enable`，并对四个单元逐个断言
   `multi-user.target.wants` 链接存在。

### 2.3 验证脚本

`scripts/verify-arch-image.sh` 新增断言：背光 udev 规则、`mrr-backlight-perms`、
`mrr-touch`/`mrr-load-touch`、boot release 下的 `mrr_gt7382.ko`、
`mrr-gpu-tuning.service` 必须不存在、`kdeglobals` 的 Darkly/Papirus、
`plasmarc` 的 Ant-Dark、`panelOpacity=2`、主题与壁纸资源、`darkly6.so`、
`/etc/xdg/kscreenlockerrc` 与用户 `kscreenlockerrc` 均为 `Autolock=false`。

模块树断言从"只有一个 7.2.0+ 树"改为"必须有 boot release 树，且不得出现
`g71f4068` 这种永远加载不上的外来版本"。

### 2.4 构建过程中暴露的两个更根本的问题

1. **属主根本设不了**。`unshare -r --map-root-user` 只映射 uid 0，
   `chown 1001:1001`、`chown mrr:mrr` 全部 `EINVAL`/`unknown user`。
   也就是说脚本里所有属主修正从来没生效过，镜像里的 `/home/mrr` 一直是
   root 所有——这正是 11-20 自动登录 `chdir() EACCES` 的根因，之前靠手工
   `chown` 掩盖。现改为 `mrr-ownership.service`（oneshot，`ExecCondition`
   判断 `/home/mrr` 所有者不是 1001 才跑，`Before=systemd-user-sessions.service`），
   在真实文件系统上一次性修正 `/home/mrr`、`/var/lib/mrr`、`/var/log/mrr`。

2. **`darkly` 是 AUR 包**，ALARM 仓库里没有，构建报 `target not found`。
   设备上是手工编的 0.5.47-1。现把它从设备重新打包成规范的
   `darkly-0.5.47-1-aarch64.pkg.tar.zst`（476 KiB，`.PKGINFO` 含 13 个依赖），
   存于 `out/packages/`，构建时 `pacman -U` 安装并断言 `pacman -Q darkly`。

## 3. 一个未结案的漂移

设备上 `~/.config/kscreenlockerrc` 在 **11-26 14:36** 被改回
`Autolock=true / Timeout=120 / LockOnResume=true`，而 11-26 09:47 才恢复成
`Autolock=false` 并冷启动验证过（空闲 195 秒不锁）。11-13 的备份是
`Timeout=2`，说明这不是手工编辑。

`Timeout=120` 恰好与 PowerDevil 的 `TurnOffDisplayIdleTimeoutSec=120` 同刻，
会重新引入"先关屏就没锁上"的竞态。目前只做了两层配置（用户级 + 系统级
`/etc/xdg`）与镜像断言，**没有找到写入者**；下次刷入后需复查该文件是否再次
被改写，若是则要抓 `auditctl`/`inotify` 现场。

## 4. 构建结果（2026-11-27 16:09）

| 项 | 值 |
|---|---|
| rootfs | `out/arch-v1/arch-desktop-rootfs.tar.gz`，2,577,113,871 B，786 包 / 318,105 文件 / 6.6 GiB |
| 镜像 | `out/arch-v1/arch-desktop-root.img.gz`，2,563,647,077 B |
| 镜像 SHA256（解压后） | `de3114c1bf2368853cc5a07a9fddb5ff78db5a8f65a33a39d207f4ecac237b70` |
| 压缩包 SHA256 | `cbdf502f23c7cbb7995440ef1624a3faee7c65865ad862e034917293a0da8eb7` |
| 逻辑/占用 | 16 GiB 稀疏，宿主占用 6.3 GiB，`e2fsck -fn` clean |
| 离线断言 | 82 项全 PASS（`out/arch-v1/arch-desktop-root.img.verify.txt`） |

模块安装的实际输出（vermagic 决定目录）：

```
+ mrr_gt7382-irq.ko          -> modules/7.2.0-g9814fb2a88ea-dirty/mrr_gt7382.ko
+ mrr_gt7382-7.2.0plus.ko    -> modules/7.2.0+/mrr_gt7382.ko
! f2fs_mrr_userdata.ko: built for 7.2.0-g71f4068cb254-dirty, not a boot release (skipped)
! rtc-pm8xxx.ko:        同上
! aw882xx.ko:           同上
```

三个被跳过的模块是 11-19 那轮留下的旧内核产物，装在镜像里永远加载不上；
运行时真正用的是 initramfs 里的同名模块与 `out/incremental-v23-wake/modules`
（本轮通过 `MRR_MODULES_SOURCE` 提供）。

### 构建期踩到的两个坑（已修）

- **CRLF**：仓库在 Windows 上编辑，写回时变成 CRLF，`#!/usr/bin/env bash\r`
  让脚本直接 `set: pipefail: invalid option name`。所有改动的脚本与配置已
  统一转 LF；`config/desktop/assets/desktoptheme/Ant-Dark/colors` 也必须 LF，
  否则 KConfig 读不到主题。
- **模块按源文件名落盘**：`mrr_gt7382-irq.ko` 原样装进去，而
  `mrr-load-touch` 只 `insmod .../mrr_gt7382.ko`，等于装了不加载。现
  `copy_mod` 支持目标名，统一落为 `mrr_gt7382.ko`。

## 5. 还没做的

**没有刷入**。刷写要回到 initramfs 诊断 shell，把 2.5 GiB 的
`arch-desktop-root.img.gz` 推进 `/run`，再跑 `install-arch-image.sh
de3114c1…`（`MRR_ARCH_REPLACE=1`），耗时半小时以上且期间设备不可用。
本次只到"镜像已生成并通过离线校验"为止。

另外记一个刚发现的小项（未进本次镜像）：设备上
`systemd-networkd-wait-online.service` 会周期性失败（16:07:54 一次），因为
`systemd-networkd` 被 preset 启用而实际管理网络的是 NetworkManager。功能无
影响（SSH、Wi-Fi 正常），但下次重建前应把 `systemd-networkd*` 一并 mask 掉，
避免"failed 单元"里长期挂一条噪音。
