# MRR-W29 Linux 桌面系统架构审计与实施路线

日期：2026-11-19（Asia/Shanghai）

> **⚠️ 本文是 2026-11-19 的历史方案，不是当前状态。**
> 文中"当前持久桌面是 Alpine + OpenRC + Xfce + Xorg""`simpledrm/KMSRO` 增量
> 更新仍有窗口拖尾""尚不具备直接交付 Arch + Plasma 6 + Wayland 的条件"等判断，
> 在一周内已全部被超越：现在跑的就是 Arch Linux ARM + systemd + KWin 6.8.3
> Wayland + Plasma 6.8.3，屏幕走原生 AUO OTM1901A 面板驱动而非 simpledrm。
>
> - 当前显示链路事实 → [显示链路收口记录](display-panel-otm1901a-verified.md)
> - 当前版本与回退基线 → [runtime 记录](current-latest-otg10-20261125.md)
> - 本文中仍然有效的部分：**分阶段验收思路**（先 proof 再 enable）、
>   **Sparse Ext4 安全扩容逻辑**、**"不要为了试用而破坏已验证基线"的原则**。

## 结论

当前项目已经具备“Linux 内核 + UEFI + 持久 ext4 桌面镜像 + 基础 GPU、触控、音频和无线”的可用基础，但还不具备直接交付 Arch Linux ARM + KDE Plasma 6 + Wayland 的条件。

主要阻塞：

1. Adreno 650 基础渲染正常，但 `simpledrm/KMSRO` 增量更新仍有窗口拖尾和残影。
2. 当前持久桌面是 Alpine 3.22 + OpenRC + Xfce + Xorg，不是 Arch + systemd + Plasma。
3. userdata 中的 16 GiB ext4 镜像已验证持久运行，但自动扩容尚未实现，也没有真实设备扩容验证。

推荐路线：保留当前稳定 Linux 基线，创建独立 Arch 测试镜像，先验证 systemd 和 Weston，再逐步进入 Plasma/KWin。

## 1. 总体架构

```text
Huawei ABL / Fastboot
        │
        ▼
UEFI payload
        │
        ▼
SimpleInit / ESP
        │
        ├── Linux Image
        ├── MRR-W29 DTB
        └── initramfs
              │
              ▼
        自定义 /init
              │
              ├── 加载硬件模块与固件
              ├── 挂载 Huawei userdata F2FS
              ├── 打开 /data/mrr-linux/arch-root.img
              ├── 创建 loop device
              └── 挂载 ext4 根文件系统
                         │
                         ▼
                  Arch Linux ARM RootFS
                         │
                         ├── systemd
                         ├── systemd-logind / udev
                         ├── NetworkManager
                         ├── PipeWire / WirePlumber
                         ├── BlueZ
                         └── Fcitx5 / Rime
                                │
                                ▼
             DRM/MSM + Mesa Freedreno + EGL/GBM
                                │
                                ▼
                         Weston 验证层
                                │
                                ▼
                         Wayland + KWin
                                │
                                ▼
                         KDE Plasma 6
```

当前实际运行路径仍为：

```text
UEFI → Linux initramfs → userdata 中 desktop.img
      → Alpine 3.22 → OpenRC → Xorg/Xfce
      → fbdev 或 simpledrm/KMSRO
```

## 2. 组件依赖与当前边界

| 层级 | 当前状态 | 目标策略 |
|---|---|---|
| Bootloader/UEFI | 已能启动 Linux；自动回退机制可用 | 保持不变，暂不重做启动链 |
| Linux Kernel | 7.2.0，MRR-W29 定制 DTS | 继续复用 |
| DTB | 屏幕、UFS、触控、音频、传感器和无线已有候选 | 以稳定候选为基线，单变量修改 |
| initramfs | 自定义 `/init`，负责模块、固件、userdata 和桌面镜像 | 增加 Arch 分支，不替换启动机制 |
| userdata | Huawei F2FS | 继续作为 Linux 镜像存储层 |
| Linux RootFS | Alpine + OpenRC + Xfce | 独立增加 Arch ARM + systemd |
| GPU | Adreno 650 / FD650，Mesa Freedreno 已工作 | 先 Weston，再 KWin |
| 显示 | simpledrm/KMSRO，存在拖尾 | 先修复或规避增量 damage 问题 |
| 触控 | GT7382 诊断模块可产生输入事件 | 接入 libinput/Wayland，后续再做原生驱动 |
| 音频 | 四通道采集、四颗 SmartPA 已验证 | 增加 PipeWire/WirePlumber |
| 无线 | QCA6390 内核闭包已验证 | 增加 NetworkManager/BlueZ 用户空间 |
| USB | USB2 串口和充电已验证 | USB3 暂不作为基础依赖 |
| 存储扩容 | 未实现 | 先人工扩容，再评估自动扩容 |

## 3. Arch Linux ARM 适配方案

Arch RootFS 必须使用独立镜像，不覆盖已验证的 `/data/mrr-linux/desktop.img`。初期只安装：

- `base`
- 实际需要的固件和工具
- `systemd`、`dbus`、`udev`
- `openssh`
- `NetworkManager`
- 基本调试工具

第一阶段验收：systemd 为 PID 1，`/dev`、`/proc`、`/sys` 和 cgroup 正常，串口、SSH、触控、网络、GPU 节点和 ext4 根文件系统均可用。

当前内核命令行带有旧的 `root=PARTLABEL=archroot` / F2FS 相关参数。接入 Arch 前必须确认自定义 initramfs 最终通过 `switch_root` 进入 ext4，不能贸然修改内核命令行。

## 4. GPU 与 Wayland 路线

已经确认：

- Adreno 650 / FD650 能被 Mesa Freedreno 识别；
- GLES 3.2、OpenGL 4.6 和 Xorg glamor 硬件渲染可用；
- 基础 shader、三角形和部分 DMA-BUF 测试通过；
- 目前没有足够证据证明 KMSRO 增量 damage 在真实桌面中稳定。

必须按以下顺序推进：

```text
DRM/MSM 检查
→ 直接 render node 测试
→ Weston + DRM backend
→ Weston + 触控
→ Wayland EGL/GBM
→ KWin Wayland
→ Plasma 6
```

验收 Weston 前必须确认 Freedreno/FD650、无 llvmpipe、无 GPU fault、无 stale pixel，并连续运行 30–60 分钟。

Vulkan/Turnip 不进入第一阶段。

## 5. KDE Plasma 6 与平板触控

Plasma 6 不应直接替换现有桌面。先安装最小 Wayland/Weston，再验证 KWin，最后加入 Plasma shell、Dolphin、Konsole、SDDM 和系统设置。

GT7382 当前是诊断轮询模块，不是最终原生驱动。触控路线为：

1. 保留 `mrr_gt7382.ko`；
2. 在 X11 中验证 libinput 映射；
3. 在 Weston 中验证 Wayland seat；
4. 设置方向、DPI 和坐标旋转；
5. 接入屏幕键盘；
6. 再评估 IRQ、休眠和原生驱动；
7. 最后优化手势和窗口布局。

## 6. Sparse Ext4 存储架构

当前结构：

```text
Huawei userdata F2FS
└── /data/mrr-linux/desktop.img
    └── Ext4 filesystem
        └── Linux desktop root
```

已验证 16 GiB 镜像的写入、fsck、卸载/重挂载和 Linux → HarmonyOS → Linux 往返。该文件是包含 ext4 的稀疏普通文件，不是 Android sparse image 格式；底层承载文件的是 Huawei F2FS。

目前容量固定，自动扩容尚未实现。

## 7. 自动扩容设计

先实现人工触发模式，再评估自动触发。

### 预检查

1. 进入维护模式；
2. 停止桌面并卸载 ext4；
3. 确认 loop device 未使用；
4. 确认 userdata 没有被 HarmonyOS 同时使用；
5. 记录镜像逻辑大小、实际占用、UUID 和 ext4 使用率；
6. 执行 `e2fsck -fn`；
7. 检查 userdata 剩余空间；
8. 创建锁和操作日志。

### 扩容顺序

```text
确认 ext4 未挂载
→ truncate 增大逻辑容量
→ losetup --set-capacity
→ e2fsck -f
→ resize2fs
→ 核验 loop 与 ext4 容量
→ 临时挂载并执行 df/UUID 检查
→ fsync 并记录 manifest
```

不建议将 `fallocate` 作为默认增长方式，因为它可能立即预留底层 F2FS 空间，削弱稀疏文件的意义。

触发阈值、步长、Android 保留空间和最大 Linux 容量必须配置化，不能把 32 GiB、8 GiB 等示例值硬编码成固定策略。

扩容失败时必须保持卸载状态，不自动重试、不继续挂载，并保留完整日志。`resize2fs` 成功后不能简单截回旧大小，因此扩容前必须保存超级块、容量和校验信息。

## 8. 启动衔接与安全边界

保持现有链路：

```text
ABL/Fastboot
→ UEFI
→ SimpleInit
→ Linux Image + DTB + initramfs
→ 自定义 init
→ Huawei userdata F2FS
→ loop ext4
→ Arch systemd
```

当前不做：

- 修改 GPT；
- 替换 ABL；
- 将 Arch RootFS 塞入 initramfs；
- 大范围修改稳定 DTS；
- 启用未经验证的 USB3；
- 直接启用永久 HarmonyOS 链式启动。

现有记录表明，永久 UEFI 菜单和从 ESP 文件直接链载 HarmonyOS 存在 SimpleInit/Android handoff 限制。当前安全流程仍是：Linux 使用 UEFI payload，返回 HarmonyOS 时恢复经过 SHA-256 验证的原厂 boot，返回 Linux 时重新写入 Linux payload。

## 9. 分阶段实施与验收

| 阶段 | 工作 | 验收标准 |
|---|---|---|
| Phase 0 | 冻结当前基线、整理 SHA-256、确认回滚 | 不刷机、不改 userdata，可恢复当前 USB/桌面基线 |
| Phase 1 | 构建最小 Arch ARM RootFS | systemd PID 1、串口、SSH、挂载 ext4 正常 |
| Phase 2 | 独立 Arch 镜像手动安装 | Linux/Android 文件隔离，旧 desktop.img 不变 |
| Phase 3 | 手动扩容实验 | QEMU 和复制镜像先通过，再做真实设备小步验证 |
| Phase 4 | Weston/DRM/GPU | Freedreno 硬件渲染，无 llvmpipe、无 GPU fault |
| Phase 5 | KWin Wayland | KWin 启动、触控输入、窗口更新无残影 |
| Phase 6 | Plasma 6 | Plasma shell、Dolphin、Konsole、登录流程正常 |
| Phase 7 | 平板优化 | DPI、屏幕键盘、触控目标、方向和全屏体验通过 |
| Phase 8 | 软件生态 | NetworkManager、BlueZ、PipeWire、Fcitx5、Firefox 逐项验证 |
| Phase 9 | 稳定性 | 长时间运行、重启、退出、空间保护和 Android 往返通过 |

## 10. 当前能力矩阵

| 能力 | 状态 |
|---|---|
| Linux 启动、UFS、userdata 访问 | 已具备 |
| 持久 ext4 镜像 | 已具备，16 GiB 固定容量 |
| Android/Linux 往返 | 已验证过 |
| Arch RootFS / systemd | 尚未验证 |
| GPU 硬件渲染 | 基础能力已验证 |
| Weston / KWin Wayland / Plasma 6 | 未验证 |
| Xfce/Xorg | 已验证 |
| 触控 | 诊断模块可用，原生驱动未完成 |
| Wi-Fi / Bluetooth 内核路径 | 已验证 |
| A2DP | 未完成 |
| 麦克风 / 扬声器 | 已验证 |
| USB2 / 基础充电 | 已验证 |
| USB3 | 未验证 |
| 自动扩容 | 未实现 |
| 休眠/唤醒 | 未完成 |
| 永久双系统菜单 | 未完成 |

## 11. 主要风险

1. GPU 显示损坏路径：基础渲染正常不代表 KWin/Wayland 稳定。
2. systemd 与自定义 initramfs 的衔接尚未验证。
3. F2FS 上稀疏文件的逻辑容量、实际占用和空间回收行为可能不同。
4. 当前没有完整 userdata 备份，真实扩容和异常断电测试存在数据风险。
5. GPU、音频、DSP、Wi-Fi、Bluetooth 依赖设备相关专有固件。
6. 休眠、唤醒、长期热稳定性和充电管理仍未完成。
7. USB3 候选曾导致 USB/ADB/Fastboot 消失，不能作为基础依赖。

## 12. 推荐执行顺序

```text
保留 Alpine/Xfce 回退
        │
        ▼
创建独立 Arch ARM 16 GiB 测试镜像
        │
        ▼
验证 systemd + 串口 + SSH + userdata
        │
        ▼
Weston 验证 DRM/Freedreno/触控
        │
        ▼
验证 KWin Wayland
        │
        ▼
部署 Plasma 6 和软件生态
```

在后续获得明确授权前，不刷写 Plasma/Wayland 镜像、不对真实 userdata 执行自动扩容、不删除 Alpine/Xfce 回退镜像，也不启用永久 HarmonyOS 链式启动。

## 13. 依据记录

- `docs/gpu-desktop-validation.md`
- `docs/gpu-trails-issue.md`
- `docs/linux-storage-validation.md`
- `docs/stable-v2-driver-audit.md`
- `docs/usb-charge-safe-v2.md`
- `docs/audio-v102-final-config.md`
- `out/desktop-v3/STATUS.txt`

## 14. 实施进度（2026-11-19 追加，2026-11-20 真机验证）

Phase 0–4 的工具链与产物已经落地。Phase 1–2 的**initramfs 侧**已在真机逐项通过；
传输通道问题已解决（串口 1.4 MiB/s），16 GiB 真实镜像已装进 userdata。
`out/arch-flash-arch-v4/` 已刷入设备并完成两次冷启动验证：触摸、userdata 可写、
只读兜底三条路径都恢复。剩下唯一未验证的环节是 `switch_root`/systemd，
用 `mrr-arch-boot enable-oneshot` 即可测，失败会自动回到诊断 shell。

| 阶段 | 交付物 | 状态 |
|---|---|---|
| Phase 0 | `scripts/phase0-baseline-manifest.sh`、`out/arch-v1/phase0-baseline.sha256` | 已完成（记录基线哈希与回退路径） |
| Phase 1 | `scripts/build-arch-rootfs.sh`、`out/arch-v1/arch-base-rootfs.tar.gz` | 已构建；session/getty/SSH 的运行期验收待真机 |
| Phase 2 | `scripts/build-arch-image.sh`、`arch-root.img`、`install-arch-image.sh` | 镜像已**真机安装**：1.16 GB 经串口 13.1 min 传入，16 GiB 写入 F2FS，解压后 SHA-256 与主机一致；loop/ext4/marker/switch 预检通过。userdata 现已恢复**可写**（r8 模块） |
| Phase 3 | `scripts/resize-linux-image.sh`、`scripts/test-resize-linux-image.sh` | 宿主侧手动扩容已自测；设备侧扩容受 initramfs 缺 e2fsprogs 限制 |
| Phase 4 | `out/arch-v1/arch-desktop-rootfs.tar.gz`、`docs/arch-desktop-stage.md` | 载荷已构建（776 包 / 6.3 GiB）；**Arch + systemd 已真机启动**（PID 1 = systemd 262，0 failed units）；**Weston 闸门已在真机通过**（FD650、60 s 存活、fault 0→0、闸门戳已写入，见验证记录第 12 节） |
| Phase 5–9 | — | 未开始（依赖 Phase 4 真机结论） |

真机验证的关键结论（详见 [Arch 分支真机验证记录](arch-real-device-verification.md)）：

- initramfs 的 12 项链路检查全部通过，包括 userdata 识别、f2fs 读写挂载、
  16 MiB 镜像写入后的整文件哈希比对、`mrr-switch-to-arch` 预检、门控三态。
- **模块 vermagic 必须与启动内核一致**：载荷里是 `7.2.0-g71f4068cb254`，
  设备内核是 `7.2.0-g9814fb2a88ea`，`insmod` 直接 `invalid module format`，
  userdata 挂不上。已重建模块并在构建期加了硬断言，v2 initramfs 内含配对模块。
- 串口（`g_serial`，`current_speed=high-speed`）实测搬运 1.16 GB 镜像用时
  **13.1 min**（平均 1.4 MiB/s、峰值 3.3 MiB/s），设备侧 SHA-256 与主机一致。
  早前记录的“4 KiB/s”是测量 bug：完成标记前缀写错，每次都在 `--timeout`
  处返回，超时值被当成了耗时。configfs mass storage 被内建
  `CONFIG_USB_G_SERIAL=y` 占用 UDC，换 gadget 需重编内核且会中断控制台，
  因此不采用。
- 启动载荷侧：`out/arch-flash-arch-v4/` 是**只换 ramdisk** 的最小差异包
  （内核 gzip 块、DTB、前 32 MiB 的 ANDROID! 头与 UEFI 阶段与已验证的 v17
  逐字节相同），FIT 40.7 MB，位于 32 MiB 偏移，尾部为全零填充。
  门控默认关闭，刷完仍进诊断 shell；首测用 `mrr-arch-boot enable-oneshot`，
  交接前自动解除门控，`switch_root` 失败不会造成启动死循环。
- `-117` 的根因不是数据损坏：checkpoint 是 `flags=0x1044`（无
  `CP_UMOUNT_FLAG`）且 `append=0`，定制判定要求"干净卸载或存在 append 块"，
  两者都不满足才拒绝。r8 去掉这条前置条件、保留边界校验，f2fs 走自己的
  roll-forward 后即可写挂载，未格式化、未 fsck，HarmonyOS 数据未动。
- 触摸配置的重解析已进 `mrr-start-desktop`：设备节点在 `event3`/`event4`
  之间反复轮转，写死任意一个都会丢触摸；现在每次启动按设备名重解析。
- **Arch 已在真机启动**（`mrr-arch-boot enable-oneshot` → 重启）：串口出现
  `Arch Linux ARM 7.2.0-g9814fb2a88ea-dirty (ttyGS0)` 登录提示，
  `cat /proc/1/comm` = `systemd`，`systemctl is-system-running` = `running`，
  `--failed` 为空，`serial-getty@ttyGS0` active，根为 `/dev/loop0`（ext4）。
  PID 1 交接与 `/dev /proc /sys` 迁移至此全部成立。


Phase 4 的定位需要说明清楚：本轮交付的是**可验证的桌面前置环境**，不是可用的
Plasma 平板。板级设备树把面板驱动关了（`&display_panel { status = "disabled" }`），
屏幕由 `simpledrm` 转发 UEFI 帧缓冲，GPU 只有 msm 的 render node，两者不在同一
DRM 设备上。这条跨设备扫描路径在 Xorg 下已经确认会留残影且未修复
（[GPU 与桌面验证记录](gpu-desktop-validation.md) 第 158–161 行：显示调查暂停、
运行时桌面退回 fbdev）。因此 desktop 镜像**默认仍是 `multi-user.target`**，
图形启动由三道闸门控制：

```text
mrr-gpu-check   →  mrr-weston --gate N  →  mrr-desktop-mode enable
（渲染器必须是 FD650）  （写 /var/lib/mrr/weston-gate-ok）  （有戳才切 graphical.target）
```

设计理由、判据映射、失败模式与"距离 Plasma 可用还差什么"见
[Arch 桌面阶段](arch-desktop-stage.md)。

实施细节、构建期阻塞与修法、真机待验清单见
[Arch Linux ARM 第一阶段实施记录](arch-phase1-implementation.md)。

### 14.1 本轮对架构的补充结论

1. **Arch 分支必须插在桌面子 shell 之前**，否则 `mrr-start-persistent` 会先占用
   Huawei userdata 并启动 Xfce，与 Arch 争用同一份存储。
2. **`switch_root` 需要两次挂载迁移**：先把根挂载点从 `/run` 移到 `/archroot`，
   再把 `/sys/kernel/debug` 从 `/sys` 下移走，否则 `mount --move /sys` 返回 EBUSY。
3. **构建期与运行期必须分离签名策略**：镜像内的 `pacman.conf` 在打包前恢复
   `SigLevel`/`DownloadUser`/`CheckSpace` 默认值，构建期的放宽不带到设备。
4. **默认关闭的启动门控是必要的**：`/data/mrr-linux/arch-boot.cfg` 使镜像损坏时
   无需重新刷写 ESP 即可回到 Alpine 桌面或诊断 shell。
5. **cmdline 遗留参数的风险确认存在**：`root=PARTLABEL=archroot rootfstype=f2fs`
   会让 `systemd-fstab-generator` 生成不匹配的 `-.mount`。本轮不改 cmdline，
   两种修法与触发条件记录在实施记录第 9 节。

### 14.2 桌面阶段的补充结论

6. **桌面必须"先证明再启用"，不能做默认目标。** simpledrm 扫描输出未验证，
   合成器一旦抢走 DRM master，屏幕上既没有登录提示也没有错误信息，诊断只能靠
   串口。因此 `sddm` 只做为 `display-manager.service` 别名被 `graphical.target`
   拉入，默认目标保持 `multi-user.target`。
7. **`systemctl enable sddm` 的正确产物是别名，不是 wants 链接。** Arch 的
   `sddm.service` 只有 `Alias=display-manager.service`，`Wants=` 写在
   `graphical.target` 自身。按 `graphical.target.wants/sddm.service` 去校验会
   得到假阴性——这是本轮实际踩过的坑，已改为断言别名。
8. **宿主 PATH 里的 busybox 多调用目录会静默换掉 GNU 工具。** 打包阶段
   `tar` 被解析成 busybox 版，`--one-file-system` 不支持，两小时的构建在最后
   一步失败。所有宿主侧构建/校验脚本现在都把 PATH 固定为系统目录，并显式要求
   GNU tar。
9. **镜像体积的固定成本在固件分包。** `linux-firmware` 在 ALARM 已拆成 14 个
   厂商分包，升级时全部进来，约 1.4 GiB 安装体积对本机无用（本机只用
   `linux-firmware-qcom`）。这属于 base 阶段既有行为，不是桌面阶段引入的；
   若要裁剪需单独验证，不能顺手 `IgnorePkg`，否则旧的整体包与新的分包会产生
   文件冲突。


