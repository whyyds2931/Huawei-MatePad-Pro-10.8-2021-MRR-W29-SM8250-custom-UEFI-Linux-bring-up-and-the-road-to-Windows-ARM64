> **找文档从这里进**：[`docs/INDEX.md`](docs/INDEX.md) — 真机现状 / 每个家族读哪篇 / 已被推翻的结论 / docs 全量 130 篇清单（2026-11-27 整理）。
>
> **要刷机 / 要最终版本**：[`release/README.md`](release/README.md) — 两套发布包（当前真机在跑的那份 + v12 基线）、SHA-256、成对刷入命令。`out/` 里是构建现场，`release/` 才是归档。
>
> **直接下镜像**：[Releases](https://github.com/whyyds2931/Huawei-MatePad-Pro-10.8-2021-MRR-W29-SM8250-custom-UEFI-Linux-bring-up-and-the-road-to-Windows-ARM64/releases) — `final-20261205`（真机当前系统）/ `v12-20261130`（v12 基线 + 匹配 vbmeta）。镜像含厂商 blob，不进 git，只走 release 附件。
>
> **根目录怎么组织的**：[`docs/cleanup-20261208.md`](docs/cleanup-20261208.md) — 哪些目录是关键信息、哪些是构建现场、哪些收进了 `attic/`。

> 2026-11-26 显示链路收口：屏幕**不是** simpledrm 转发，是原生 AUO OTM1901A
> 双 DSI 面板驱动（`panel-auo-otm1901a.c`），PHY 时序取自 ABL 寄存器 dump，
> 刷机 DTB 为 `...-gravity-v10-radios.dts` 顶层。`dts/sm8250-huawei-mrr-w29.dts`
> 里 `display_panel` 的 `disabled` 是**分层基线默认值**，不是"驱动没做"。
> 同时 GPU 与 display 已合回同一 DRM 设备（`separate_gpu_kms` 参数改名废弃），
> simpledrm/KMSRO 跨设备扫描路径不复存在。详见
> [显示链路收口记录](docs/display-panel-otm1901a-verified.md)。

> 2026-11-25 USB 后续：当前为 mic4 内核加启动 loop 竞争修正及独立充电驱动修正。USB3、快充和 OTG **尚未验收**；实际板级接线、旧方案冲突和恢复步骤见 [USB7 排查记录](docs/usb7-board-charger-and-boot-20261125.md)。
>
> 2026-11-25：内置麦克风 mic4 已通过重启、短时待机及用户人声录音回放确认，见 [麦克风已验证配置与恢复说明](docs/microphone-mic4-verified-20261125.md)。早期 v84 的非零 PCM 测试不算声学验证。
>
> 早期真机记录、备份校验与回退范围见 [2026-11-10 审查记录](docs/recovery-audit-2026-11-10.md)。历史测试不能替代当前候选包的验证。

# MatePad Pro 10.8" 2021 (MRR-W29) — UEFI + Linux → Windows ARM64

> 本项目把华为 MatePad Pro 10.8" 2021（MRR-W29 / HWMRR-Q / 骁龙 870 / SM8250-AC）
> 改造成可以跑自定义 UEFI、Linux，最终目标是 **Windows ARM64**。
> 本轮目标是 Linux 移植。此前设备已经由用户恢复出厂设置，当前系统可启动，但没有可用的 `su`；不能再声称原数据与 root 始终完好。

构建位置、WSL 内核 checkout 和增量编译缓存见
[WSL 增量编译说明](docs/wsl-incremental-build.md)。重点是：源码放在 WSL 的
`$HOME/matepad-linux-kernel`，缓存放在 `$HOME/matepad-linux-build`，不要删除
`KBUILD_OUTPUT`，Windows 工作树只保存项目脚本和最终产物。

## 当前状态（2026-11-11）

| 里程碑 | 状态 |
|---|---|
| EDL 读写 / 已解锁 Fastboot / ADB | 本机可用；Fastboot 临时 boot 对原厂与候选镜像均失败 |
| 新版 EDK2 + 原厂 ABL DTB | 已刷入并由用户确认进入 SimpleInit 菜单 |
| 完整 96 MiB boot 自动恢复 | 已独立读回，与本轮原厂备份 SHA-256 一致 |
| 完整系统回退 | 另行恢复原厂 patch 并回读一致，ADB 确认启动完成 |
| 当前主线内核进入 shell | v5 用户照片确认 /init、initramfs 提示和 shell；UFS 已枚举。随后黑屏，尚未达到稳定可用 |
| v6 真机测试 | 已进 shell，用户确认数分钟保持画面、未自动重启；USB 报 failed to enable ep0out，尚不能交互 |
| v7 诊断包 | 本轮在早期 UEFI 页表更新时异常；已手动恢复完整 boot/patch 并回读校验。新增 Linux 日志保存尚未真机验证 |
| v8 / v9 | v8 越过 UEFI 异常；v9 修复 4K UFS 上的日志挂载，成功读回约 155 秒内 5 次持久快照；尚无可用 USB 交互 |
| v10 | 补充 UTMI 时钟选择后 USB 串口可交互，UDC configured/high-speed；运行到约 575 秒，4 KiB 分块读回日志的 SHA-256 校验通过。大段无节流传输仍丢字节 |
| v11 | 用户确认显示文字清晰稳定；实测 GT7382 ID=7382，在线诊断驱动产生输入事件，屏幕触摸轨迹位置正确，已记录多点与松手事件 |
| v12 | 显示/触摸复测通过；原厂 ADC 通道给出 25.5–25.6°C 电池温度，错误阈值已移除；触控早期自动绑定失败，稍后重新绑定成功，正在修复启动时机 |

v13 已实机验证触控自动绑定，以及三组 CPU 的相邻频率切换和低于 1GHz 的受限负载调频；测试后已恢复 powersave。用户确认最低频率下显示和触控正常。RT8555 背光改用连续写入 10 位亮度后，用户确认整屏变暗并恢复；在线配对背光模块已通过系统接口调节、范围检查及卸载恢复测试。

当前保留 v13 Linux 测试状态，优先通过 USB 串口诊断。Windows 本轮端口为 COM26（重新枚举后可能变化）。背光总线和配对驱动另由 RAM 中的诊断模块启用，尚未写入启动包；当前亮度已恢复 74。
`scripts/serial-command.py` 用于短命令；读取完整日志用 `scripts/serial-pull.py`，它会分块并核对完整 SHA-256。
`scripts/serial-push.py` 可校验上传到 `/run`，不自动执行上传内容。
显示与手指输入已通过初步实机测试，触控暂用诊断轮询模块；电池温度已接入本机 ADC 与原厂曲线，绝对温度尚未外部标定。背光诊断接口 `/sys/class/backlight/mrr_rt8555_diag` 仅开放 1 至加载时亮度（本机 74），拒绝零亮度与熄屏，尚未开放全亮度范围。Xfce 已在 RAM 中运行，用户确认桌面触控、菜单和文件夹正常；尚无原生 DSI 面板驱动、已验证的充电/休眠管理。UEFI 内存保护临时绕过及显示资源保留参数仍需后续修复。

### 桌面与双系统存储

桌面已安装到 userdata 新目录中的 16 GiB ext4 文件，约 15 GiB 可用。v15 实机完成 Linux → HarmonyOS → Linux 往返，自动打开桌面，测试文件保留；用户确认桌面、触控和图标正常。24 MiB 可写 home 的 patch 桌面方案已弃用，`candidate-v14` 禁止刷入。

安装路径为 `/data/mrr-linux/desktop.img`，保留 HarmonyOS 和现有分区；按用户要求未做整盘备份。已确认此前主线 F2FS 拒绝挂载源于华为检查点标志位重排及追加 NAT/SIT 日志，不能据此认定分区损坏。新目录为 root:root 0700，镜像 0600，带明确 SELinux 标签。初装全镜像哈希与安装后的原版 fsck 均通过。

电脑 QEMU 的五阶段主线/华为往返、F2FS fsync 后恢复、嵌套 ext4 文件与原子保存后的崩溃恢复均通过。真实安装使用单独的 `build-huawei-f2fs-userdata.py` 模块，显式开放已识别的本机分区；原 COW 模块仍禁止用于真实分区。正式运行时 userdata 和 ext4 可写，正常退出先卸载两层。任意硬件断电、系统升级和清理行为仍未完整验证。详见 [存储验证记录](docs/linux-storage-validation.md)。

屏幕键盘、192 DPI、大图标和单击打开已集成并通过用户确认。`out/desktop-v2/desktop-16g.img.gz` 是初装桌面镜像，不能直接刷入 boot/patch，也不能覆盖已有桌面文件。当前 UEFI 仍为自动回退测试机制：Linux 退出后能回 HarmonyOS，重新进入 Linux 仍需电脑写入 UEFI boot。永久 UEFI 双系统选择菜单正在验证，尚未完成。

### Arch Linux ARM 分支（initramfs 侧已真机验证）

路线图 Phase 0–4 的实现与产物已就位，**不修改现有 Alpine 桌面链路**：

- `out/arch-v1/arch-base-rootfs.tar.gz` — 最小 Arch ARM aarch64 根文件系统（systemd 262、sshd、NetworkManager、PipeWire、Mesa）
- `out/arch-v1/arch-root.img.gz` — 16 GiB 稀疏 ext4，卷标 `ARCHROOT`，放在 userdata 的 `mrr-linux/arch-root.img`，与 `desktop.img` 并列
- `out/arch-v1/initramfs-arch-v2.img` — 在 stable-v2 initramfs 上追加 Arch 分支，原 `/init` 桌面逻辑不变；内含**与设备内核配对**的 f2fs 模块
- 启动门控：`/data/mrr-linux/arch-boot.cfg` 写入 `ARCH_BOOT=enabled` 才会切到 Arch；默认关闭，损坏时无需重刷即可回退

构建与安装全部不需要 root（用户命名空间 + `qemu-aarch64` binfmt + `mke2fs -d`）：

```bash
scripts/build-arch-rootfs.sh base      # 构建 rootfs
scripts/build-arch-image.sh            # 生成 16 GiB 稀疏 ext4
scripts/verify-arch-image.sh           # 离线校验（e2fsck/debugfs）
scripts/build-arch-initramfs.sh        # 注入 Arch 启动分支
```

注入 initramfs 时，`ARCH_KERNEL_RELEASE=<uname -r>` 会把"模块必须与内核版本一致"
变成硬校验，`ARCH_MODULE_DIR=<dir>` 可注入按该内核重建的 `.ko`。真机上正是这条
不匹配（载荷 7.2.0-g71f4068 vs 内核 7.2.0-g9814fb2a88ea）让 userdata 完全挂不上。

设备侧（诊断 shell 内）：`install-arch-image.sh <sha256>` → `mrr-arch-boot enable` → 重启。
真机验证结果（12 项通过 / 3 处缺陷 / 通道实测）见
[Arch 分支真机验证记录](docs/arch-real-device-verification.md)，
实现细节见 [Arch 第一阶段实施记录](docs/arch-phase1-implementation.md)，
扩容见 [手动扩容手册](docs/linux-image-resize.md)。

### Arch 桌面阶段（Weston 闸门，默认不进图形）

`stage=desktop` 在 base 之上加入 Weston、Plasma 6、SDDM、CJK 字体与 fcitx5，
并附带三个设备侧工具。**镜像默认仍是 `multi-user.target`**：板级设备树把面板
驱动关掉了，屏幕由 `simpledrm` 转发 UEFI 帧缓冲，GPU 只有 msm 的 render node，
这条跨设备扫描路径在 Xorg 下已确认会留残影且未修复（见
[docs/gpu-desktop-validation.md](docs/gpu-desktop-validation.md)）。所以桌面必须
先被证明、再被启用：

```bash
scripts/build-arch-rootfs.sh desktop   # 构建桌面前置 rootfs
ARCH_STAGE=desktop scripts/build-arch-image.sh   # 产出 arch-desktop-root.img
```

产物（`out/arch-v1/`）：`arch-desktop-rootfs.tar.gz`（2.5 GB，776 包 / 6.3 GiB）、
`arch-desktop-root.img.gz`（2.5 GB，16 GiB 稀疏 ext4，`e2fsck` clean）、
`arch-desktop-root.img.verify.txt`（41 项断言全 PASS）。
产物带 `-desktop` 只是为了不覆盖已验证的 base 镜像；设备侧仍写入 `arch-root.img`。

设备侧三步（串口/SSH 均可）：

```sh
mrr-gpu-check            # 渲染器必须是 FD650，不能是 llvmpipe
mrr-weston --gate 60     # 真实 DRM 后端跑 60 秒，通过才写闸门戳
mrr-desktop-mode enable  # 有戳才允许把默认目标切成 graphical.target
```

2026-11-20 晚真机进展：闸门一（FD650）与闸门二（60 秒 DRM 后端存活、
GPU fault 0→0）均已通过，闸门戳已写入。闸门二首跑的 seat 交接失败已定位
根因（残留 active 的 `getty@tty2` 使 `systemctl start` 成为空操作）并修复
（restart + 完成标记 + drop-in 清理），见
[真机验证记录第 12 节](docs/arch-real-device-verification.md)。
`mrr-desktop-mode enable`（切 graphical.target）尚未执行。

设计理由、判据映射与失败模式见
[Arch 桌面阶段](docs/arch-desktop-stage.md)。


## 当前可复现状态

仓库现在包含一个可复用的 Linux bring-up 流程：

- `dts/sm8250-huawei-mrr-w29.dts`：MRR-W29 板级设备树，保留真实屏幕帧缓冲
  `0x9c000000`、实测 1600×2560 屏幕几何；触控按 Huawei VA 源码描述为
  I2C13 / Goodix GT7382。原有不兼容的通用节点保持禁用，诊断模块通过确认型号后注册输入设备。
- `dts/sm8250-huawei-mrr-w29-bringup.dts`：首启动 DTB，只打开可观测的
  framebuffer/UFS/USB/按键路径，暂时关闭依赖专有 blob 的 GPU、DSP、相机和音频。
- `config/mrr-w29.fragment`：从 dagu 项目提炼的 SM8250 启动配置，所有启动链
  驱动编译进内核。
- `scripts/setup-kernel.sh`、`scripts/apply-dts.sh`、`scripts/build_kernel.sh`：
  不再依赖原作者的绝对路径，可通过环境变量在 Linux、WSL 或容器里构建。
- `scripts/pack-esp.sh`：把 Image、DTB、initramfs 和扁平 SimpleInit 配置打包成
  64 MiB FAT ESP；默认放在 `patch` 分区使用。

当前源码来自维护镜像的 `7.2.0` 分支；WSL 在 ext4 中编译以避免 NTFS 大小写文件名冲突。
测试产物按 `out/candidate-v2/`、`out/candidate-v3/` 隔离；不得混用旧 `out/` 文件。
`patch` 原本包含系统 EROFS 文件系统，并非空闲分区，恢复 boot 后仍需恢复原厂 patch 才算撤销本轮全部写入。
仓库不提交任何专有固件。下文保留的旧操作笔记应结合审查记录阅读，不能直接视作当前刷写配方。

## 从新电脑继续（最短路径）

```bash
# 0. 工具
brew install python3 gh              # macOS；Linux 用 apt
gh auth login
# Android 平台工具 + adb

# 1. 内核源码（postmarketOS 维护的 SM8250 主线 fork，sm8250-7.2.0）
./scripts/setup-kernel.sh
# ⚠️ 克隆**绝不能打断** ✗——被打断会导致工作区 94924 个文件没检出
#    修复：rm -f .git/index.lock && git reset --hard HEAD

# 2. 安装 DTS（脚本会自动更新 qcom/Makefile）
./scripts/apply-dts.sh

# 3. 首次启动配置检查
python3 scripts/validate_dts.py

# 4. 编译（Linux/aarch64 原生最省事；macOS 走虚拟机）
./scripts/build_kernel.sh
# 产物：out/Image-mrr-w29 + out/sm8250-huawei-mrr-w29-bringup.dtb

# 5. 编译会同时生成匹配的诊断触控模块；使用同一个 OUT 构建 initramfs
./scripts/make-initramfs.sh
./scripts/pack-esp.sh
./scripts/pack-patch.sh out/mrr-w29-esp.img /path/to/boot.img out/mrr-w29-patch.img
```

如果要启用完整 DTS 的 DSP、GPU、音频或触控路径，先从同一台设备提取固件，
再暂存到未跟踪的输出目录：

```bash
./scripts/stage-firmware.sh out/firmware /path/to/mrr-w29/vendor/firmware
```

脚本会递归查找每个 blob，并在发现缺失或同名歧义时停止，不会用 dagu/pipa 的
固件静默替代。首轮内核仍建议使用默认的 `bringup` DTB。

可用环境变量覆盖默认位置：

```bash
KERNEL_SRC=/path/to/linux KBUILD_OUTPUT=/path/to/out \
  CROSS_COMPILE=aarch64-linux-gnu- JOBS=8 ./scripts/build_kernel.sh
```

## 设备事实（必读）

- **EDL**：USB VID/PID `05c6:9008`，`Auth=None`，programmer `HuaweiCommon_865870_devprg`
- **分区（华为 GPT 无 `boot`，是 `kernel`；Android boot 在 LUN4）**
  | 分区 | 位置 | 我们放了什么 |
  |---|---|---|
  | `patch`（256MB, LBA 0x2E200）| LUN0 | **ESP(FAT, 0-64MB)** + **STOCKBOOT blob(+64MB, 24MB)** + fb dump(+128MB) + 诊断块(+0x8FC0000) |
  | `reserved1`（8MB, sector 10248）| LUN0 | `simpleinit.uefi.cfg` + `simpleinit.log` |
  | `cache` | LUN0 | ESP 副本（**Android 每次启动会擦掉** ✗，不用了）|
  | `boot`（sector 67334）| **LUN4** | 平时=原厂；测试时=我们的 payload |
- **boot 分区尺寸限制**：`kernel_size ≤ 6,110,000`（ABL 才接受）
- **ESP 配置**：SimpleInit 必须用**扁平点号键**（`a.b.c = value` 每行一个 ✓）
  块语法与一行多键**会被静默忽略** ✗
- **`/sdcard` 在 Magisk root 上下文不可见** ✗ ⇒ `su -c dd` 的源/目标必须用 `/data/local/tmp/` ✓
- **读日志全自动**（不需要 EDL ✗）：
  `adb shell su -c 'dd if=/dev/block/by-name/reserved1 of=/data/local/tmp/r.bin bs=4096 count=2040'` + `adb pull`

## 自动化闭环（已验证 ✓）

```
adb push payload → su dd of=/dev/block/by-name/boot      # 0.03s
adb reboot
  → payload 启动 → SimpleInit → AlterLinux 内核
  → AutoReturnDxe 在入口点把【原厂 boot】写回 boot 分区
长按电源 10-20 秒 → 重启 → ★ Android ★
adb + su 读 reserved1 日志 → 分析 → 下一轮
```

## 文件说明

- `release/` — **唯一最终版本**。`final-2026-12-05/` 是真机当前在跑的系统，`v12-2026-11-30/`
  是它的构建基线；带 `SHA256SUMS`、`STATUS.txt` 和刷入说明。别从 `out/` 里随手捡镜像刷。
- `attic/` — 从根目录收下来的散落物（一次性脚本、`.tmp-*` 诊断、散落镜像），**只移动未删除**，
  见 `attic/README.md`。
- `docs/uefi-line-standalone.md` — **UEFI 线剥离后的唯一入口**：原理 / 结构 / 踩坑全集 / 与当前 recovery 线的边界（2026-11-28）
- `docs/uefi-port-notes.md` — 历史笔记（§1-21）。逐条坑与根因，接手可查
- `dts/` — MRR-W29 设备树；只借鉴 dagu/pipa 的 SM8250 公共拓扑，面板、触控、
  电源和音频节点按华为实测资料单独保留。`simple-framebuffer` 地址
  `0x9c000000` 与本机内核实测地址一致 ✓
- `edk2-src/` — 关键源码：
  - `AutoReturnDxe.c/.inf` — 自动回退驱动（**踩坑：`AUTO_RETURN_STOCK_MARKER_BYTES` 必须=9**，`"STOCKBOOT"` 是 9 字符，写成 8 会让 blob 校验永远失败 ✗）
  - `MrrButtonsDxe.c/.inf` — 本机按键驱动；v18 已接入固件，模拟输入检查通过，实体按键待验证，见 [菜单验证记录](docs/uefi-menu-validation.md)
  - `PlatformMemoryMapLib.c` — **EBS 根因修复**：runtime 条目必须 64KB 对齐
- `scripts/build_kernel.sh` — 可移植的编译脚本（含配置断言和产物复制）
- `scripts/env.sh` — 内核源码、输出目录、交叉编译器和 DTB 名称配置
- `config/mrr-w29.fragment` — MRR-W29 首启动内核配置
- `firmware/README.md` — 从本机固件 dump 暂存专有 blob 的清单
- `docs/huawei-opensource-mrr-w29.md` — 从 `MRR-W29-W39_HarmonyOS4.0.0_opensource.tar.gz`
  核对出的 MRR-W29 VA 板级事实（board id、AUO 面板和 Goodix GTX8 触控）
- `docs/linux-bringup-plan.md` — dagu 可复用部分、MRR-W29 差异和 M1–M4 验证门
- `scripts/gen_memmap.py` — 生成 `PlatformMemoryMapLib.c`（⚠️ 手改会丢失，需同步）

## 下一步

1. 在真实 MRR-W29 上完成 `bringup` DTB 的 M1（早期日志）和 M2（UFS）验证；
   先把屏幕/存储/USB 变成可观测的硬件事实，再逐项打开专有外设。
2. 内核编好 → **ESP 扩到 64MB**（主线 Image 约 25-35MB ✗ 装不下 32MB ✗）
   并重排 patch 分区 + 同步改 `AutoReturnDxe` 的 `AUTO_RETURN_STOCK_OFFSET`
3. 首版使用 UEFI 提供的 framebuffer；确认内核能稳定启动后，再实现 AUO OTM1901A
   面板和 Goodix GTX8 触控驱动。
4. 目标 **M1**：内核打印 sm8250 早期信息 → **M2**：**UFS 起来**
   （⇒ 内核自己写日志 ⇒ 迭代彻底零人工）
5. 之后再转 **Windows ARM64**：ACPI/DSDT（可照抄 `Platform/Lenovo/sm8250/AcpiTables/j716f/`）
   —— 见笔记 §21


~~GPU 加速桌面拖动窗口仍有会自动消失的旧边框和拖尾~~ —— 该缺陷的前提（Freedreno
渲染后由 simpledrm 影子帧缓冲跨设备扫描）已随原生面板驱动上线而消失，见
[显示链路收口记录](docs/display-panel-otm1901a-verified.md) 第 7–8 节。
`docs/gpu-trails-issue.md` 仅作历史证据保留，"残影已消失"尚未做过专项回归验收。

- USB3 MMIO/board ID fix and validation: docs/usb9-usb3-mmio-and-board-id-20261125.md

- Current flashed OTG10/runtime record: docs/current-latest-otg10-20261125.md
