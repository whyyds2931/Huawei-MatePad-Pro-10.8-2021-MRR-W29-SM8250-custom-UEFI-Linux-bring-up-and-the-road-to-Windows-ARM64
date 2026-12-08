# 全项目整合版 v2（2026-11-29）

> 状态：**权威**。取代 `consolidated-v1`。v1 的 4 处错误见 §2。
> 产物 `out/arch-flash-consolidated-v2/`，sha256 `64300ad1…`。

## 1. 为什么会有 v2

v1 的做法是"以全绿基线为底，把相机搬过去"，方向对，但**载荷选择上做了三个默认假设**，
每一个都会让某项已修好的功能静默失效。用户追问"熄屏、休眠都整合了？整个项目都扫了？"
之后重新逐项核对 docs/ 130 篇 + 两个基线镜像，找出下面四条。

## 2. v1 的 4 处错误

### 2.1 复用了相机线的 initramfs → 熄屏不灭背光

`out/arch-flash-camss-v31/_work/ramdisk.img` 里：

| | golden（mic4-arch-uuidfix） | v31（相机线） |
|---|---|---|
| `mrr_rt8555.ko` | `d8166ac7…` 12,280 B | `0ff9cc0f…` 11,728 B |

`d8166ac7` 正是 `display-sleepfix1-result.md` 记录的修复版，串口打印
`blank support v1`；`0ff9cc0f` 是更早的版本，明确**拒绝零亮度**
（`backlight_get_brightness()` 得 0 → `-ERANGE` → 强制改回 power on）。
所以 DPMS Off 时背光根本不灭 —— 这就是用户说的"熄屏没了"。

v1 用了 v31 的 ramdisk，等于把这项修复丢回去。

### 2.2 背光模块参数名不匹配

- v31 的 `/bin/mrr-start-backlight`：`insmod mrr_rt8555.ko max_level=910`
- golden 的 ko 参数：`parm=brightness_limit:Accepted brightness ceiling, 1..910 (default 910)`

`max_level` 是旧 ko 的参数。用 golden 的 ko 配 v31 的脚本 → insmod 报
unknown parameter → 背光整条不亮。**两个"都是好的"拼在一起就是坏的。**

v2：golden 的脚本 + golden 的 ko，默认 910，不必传参。

### 2.3 内核配置只补了 SMB5

v1 的结论是"v31 配置只差 SMB5 一项"。这个结论的对比对象错了 —— 比的是
"改 SMB5 前后的 v31"，不是"v31 vs golden"。实际差异 39 项，丢功能的三项：

| 配置项 | golden | v31 | 后果 |
|---|---|---|---|
| `CONFIG_CHARGER_QCOM_SMB5` | `=y` | `not set` | 充电/OTG 回退 |
| `CONFIG_QCOM_FASTRPC` | `=y` | `=m` | 重力/ALS → 自动亮度、自动旋转 |
| `CONFIG_F2FS_FS` | `not set` | `=m` | 多编主线 f2fs，与定制 `-t f2fs` 混淆 |

`FASTRPC=m` 是 11-28 已经踩过一次的坑：init 里无人 `insmod` → `/dev/fastrpc-sdsp`
不出现 → hexagonrpcd 不跑 → SEE 只回类型名 → 传感器静默失效。当时是在 rootfs
补 `modules-load.d/fastrpc.conf` 并往 ramdisk 塞 `fastrpc.ko` 绕过去的；
回到 golden 的 `=y` 才是干净解法。

v2 三项全部回 golden 值。`olddefconfig` 后与 golden 只剩 24 项相机项 +
`CONFIG_DVB_CORE`（相机连带）+ `CONFIG_BACKLIGHT_RT8555=n`（golden 无此符号），
两项无害。

### 2.4 触摸总线 400 kHz 被 golden 基线覆盖

- `golden.dts`：`/soc@0/geniqup@ac0000/i2c@a94000` = **100 kHz**
- 11-27 记录：已刷入并验证 400 kHz，17 B 事务 2.16 ms → 0.62 ms，83 B 8.35 → 2.18 ms

golden（`latest-mic4-arch-uuidfix`）是 400k 补丁**之前**的基线 ——
11-27 是在它之上打补丁产出另一个镜像。以 golden 为底就等于回退到 100 kHz。

v2 用 `.scratch/i2c400-v2/patch-fdt.py`（只改 4 字节属性值，blob 布局不变）
把该节点改回 400000，文件仍 136,078 B。

## 3. v2 的三块载荷

### 3.1 内核

- release 仍 `7.2.0-g9814fb2a88ea-dirty` → rootfs 里的 `s5k3l6` / `mrr_rt8555` /
  `mrr_front_mclk` / `qcom-iris` 都不用重编
- 相机内建 `=y`：`MEDIA_SUPPORT`、`VIDEO_DEV`、`V4L2_FWNODE`、`V4L2_ASYNC`、
  `VIDEOBUF2_*`、`VIDEO_QCOM_CAMSS`、`VIDEO_HI846`、`VIDEO_OV13B10`、
  `SM_CAMCC_8250`、`I2C_QCOM_CCI`
- 功能回 golden：`SMB5=y`、`FASTRPC=y`、`F2FS_FS` 不编
- 符号核对：`fastrpc_rpmsg_probe` / `camss_probe` / `hi846_probe` / `cci_probed` 均内建

### 3.2 DTB

基底 `golden.dts` + `camera-onto-golden.dtsi`（6 段相机覆盖）→ dtc → 400k 补丁。

相对 golden：**+7 节点 / −1 节点**（camss `port@1/endpoint`），属性差异 9 个节点
全部是相机项。前缀部分与 golden **逐字节相同**（节点字符偏移都一致，例如
`backlight@11` 均在 @48773），说明覆盖层没有碰到任何既有配置。

与 golden 一致的既有状态（不是"没配"，是 golden 本来就如此）：

| 节点 | status | 原因 |
|---|---|---|
| `backlight@11` | disabled | ktz8866 不得绑 0x11，GPIO139 留给声卡 |
| `otg-vbus@75` | disabled | 供电由 typec 走，golden 亦然 |
| `speaker-amp@36` | disabled | AW88262 由模块自建 i2c client |
| `touchscreen@5d` | disabled | 触摸走 sysfs `new_device`，无 of_node |
| `typec@1500` | okay | — |
| `i2c@a8c000` | 400k | 背光总线（golden 原有） |
| `i2c@a94000` | **400k** | 触摸总线，本次补回 |

### 3.3 initramfs

以 golden 的 ramdisk 为底，做**条目级** cpio 合并（不重新打包目录，避免权限位
与条目顺序漂移）：改 `/init` 一处，加 4 个文件。

自检：新增 4 / 缺失 0 / 仅 `init` 内容变化 / 476 个文件权限与 golden 全一致。

**刻意不合并**的东西：

- `mrr_rt8555.ko` 用 golden 的 `d8166ac7`（blank support v1）
- `f2fs_mrr_userdata.ko` 用 golden 的 `38e44915`（11-27 全绿验证过；v31 的 822 KB 版
  text 更大但未经全绿验证）
- `quota_tree.ko` / `quota_v2.ko` 保留（golden 的 init 会 insmod）
- `fastrpc.ko` 不再加（内核改回内建）

## 4. initramfs 里 60 个 `7.2.0+` 模块：既有状态，不是回归

golden 和 v31 的 ramdisk 都含 60 个 vermagic `7.2.0+` 的 v90 音频模块，而内核
release 是 `7.2.0-g9814fb2a88ea-dirty` —— 这些 insmod 必然失败。

真正能在 initramfs 阶段加载的只有 8 个 `-dirty` 模块：
`f2fs_mrr_ro`、`f2fs_mrr_userdata`、`mrr_gt7382`、`mrr_rt8555`、`overlay`、
`rtc-pm8xxx`、`leds-qpnp-vibrator-gpio`、`snd-soc-spdif-tx`。

刚好就是启动必需的：挂载、触摸、背光、振动、RTC、SPDIF。音频由 rootfs 的
`/lib/modules/<release>/` 提供。v2 未改变这个事实，但值得写下来 —— 因为
**下次有人想"清理 ramdisk"就会把这批看似多余的模块删掉，删了不影响启动，
但会让人误以为音频是从 initramfs 起来的**。

## 5. 熄屏 / 休眠 / 其余已修项在哪

这是本次追问的核心。答案：**大部分不在 recovery 分区里**。

`/mrr-linux/arch-root.img`（userdata 里的 ext4 文件镜像）承载：

| 项 | 载体 |
|---|---|
| 息屏灭背光 | `mrr-display-backlight.service` + `powerdevilrc` 120 s + `kscreenlockerrc` |
| 休眠 | `sleep.target/suspend.target` mask 状态、`99-mrr.conf`、`powerdevilrc` 三档 |
| 亮度权限 | `99-mrr-backlight.rules` + `mrr-backlight-perms.service` |
| 自动亮度 | 用户级 `mrr-auto-brightness.service` + `~/.local/bin/mrr-auto-brightness` |
| 触摸服务 | `mrr-touch.service` + `mrr-load-touch` + boot release 下的 `.ko` |
| 视频硬解 | `qcom-iris.ko` v5 + 华为签名 `venus*` 固件 |
| 桌面外观 | `config/desktop/` 已固化进构建链 |

`power-suspend-serial-fix-20261126.md` 有一句决定性的记录：
运行中的 `/` 就是 `losetup` 里的 `/dev/loop0 ← /mrr-linux/arch-root.img`，
所以那些 `/etc` 修复**已经写进镜像文件本身**，重启和整镜像重拷都不会丢。

因此：**刷 recovery 不会丢熄屏/休眠**。真正会丢的是重建 `arch-root.img`，
那必须跑 `scripts/verify-arch-image.sh` 并对照 `image-drift-bake-20261127.md`。

## 6. 刷写与验证

```bash
fastboot flash recovery_vbmeta recovery_vbmeta-consolidated-v2-unlocked.img
fastboot flash recovery        recovery-consolidated-v2.img
fastboot reboot recovery
```

验证清单见 `out/arch-flash-consolidated-v2/STATUS.txt` 末尾九条，核心三条：

```sh
dmesg | grep -i "blank support v1"          # 背光模块是修复版
od -An -tx4 /sys/firmware/devicetree/base/soc@0/geniqup@ac0000/i2c@a94000/clock-frequency
                                            # 应为 00061a80（400 kHz）
ls /dev/fastrpc-sdsp                        # 自动亮度/旋转的前提
```

## 7. 工具与可复现

| 脚本 | 作用 |
|---|---|
| `.scratch/consolidate/kcfg2.sh` | 在 v31 配置上恢复 SMB5/FASTRPC/F2FS 三项 |
| `.scratch/consolidate/cfgdiff.py` / `cfgdiff2.py` | 配置差异分类（相机项 vs 功能项） |
| `.scratch/consolidate/mkramdisk.py` | golden ramdisk 条目级合并 |
| `.scratch/consolidate/verify-rd.sh` | 合并结果比对 golden（文件/权限/内容） |
| `.scratch/consolidate/pack2.sh` | 打 FIT 并回填 96 MiB 分区 |
| `.scratch/i2c400-v2/patch-fdt.py` | 400 kHz 单属性改写 |
| `.scratch/consolidate/verify-v2.sh` | FIT 三组件 sha 交叉核对 |
| `.scratch/consolidate/vmcheck.sh` | ramdisk 内全部 .ko 的 vermagic 一致性 |
