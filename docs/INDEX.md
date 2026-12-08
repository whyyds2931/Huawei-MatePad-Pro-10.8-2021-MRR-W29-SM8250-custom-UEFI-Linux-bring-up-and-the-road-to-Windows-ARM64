# 项目索引（唯一入口）— 2026-11-27 整理版

> 这份索引回答三个问题：**现在真机是什么状态**、**哪个文档能信**、**哪些结论已经被推翻**。
> 只做归类与标注，**没有移动或删除任何文件**。后续归档动作见第 6 节。
>
> **2026-12-08 更新**：最终版本已收进 `release/`（两套包 + 哈希 + 刷入说明），根目录散落物收进
> `attic/`，构建现场（`out/`、`logs/`、`.scratch/`）原位保留。动作清单见
> [`cleanup-20261208.md`](cleanup-20261208.md)。

---

## 0. 现在真机是什么状态（只看这 6 篇）

| 文档 | 内容 |
| --- | --- |
| `docs/storage-v1-implementation-20261206.md` | **已部署：20 GiB 根镜像＋动态扩容**。两轮 Linux/鸿蒙往返和数据校验通过；next-boot 自动排队已启用，空间不足时计划下次启动 +4 GiB，不自动重启；含离线备份和系统切换记录 |
| `docs/dynamic-storage-coexistence-20261206.md` | 存储设计 v2 档案与 P0–P6 验收目标；真实接口、代码和完成范围以实施记录为准 |
| `docs/firefox-resize-investigation-20261206.md` | **Firefox 缩放未修好**：原生合成和刷新同步实验均已撤回；已复现真实交互缩放停顿，继续定位 GTK 外框与浏览器画面同步 |
| `docs/resize-lag-fix-20261205.md` | **最新缩放卡顿修复（用户已确认）**：定位 Darkly 应用控件绘制开销，在线切到 Breeze 后原 Dolphin 尺寸更新约 4.9→32 次/秒；用户确认明显流畅、拖影基本消失，附备份与回退 |
| `docs/restore-latest-20261205.md` | **最新恢复状态**：v12 内核/DTB 配合 12 月 1 日实际 rootfs 导出恢复；COM30，原桌面与触摸已由用户确认 |
| `docs/consolidated-v12-usb-20261130.md` | **当前真机最新稳定版**：v12 已刷入；DWC3 dual-role、Type-C、role-switch、xHCI、COM27 与 MSM DSI/Plasma 同时正常，自动守卫 `udc=1 dsi=1 plasma=1` 通过，用户现场确认 USB 已修好；未追加鼠标/U盘测试矩阵 |
| `docs/consolidated-v9-v11-20261129.md` | v9-v11 演进记录：v9 离线 ext4 修复；v10 稳定回退基线；v11 dual-role 成立但因 10 秒 deferred-probe 截止导致 MSM DPU `-110` 黑屏，已被 v12 修复并取代 |
| `docs/consolidated-v8-20261129.md` | v8 硬件整合基线：COM27、F2FS r9、Arch/Plasma、GT7382、Primary TDM/四 SmartPA、双 RT8555 全部实机通过，systemd running / 0 failed；其功能由 v9/v10 继承 |
| `docs/arch-latest-progress-20261127.md` | **Arch 全量进度主线**：当前已推进到 consolidated-v12，保留 ext4、音频、麦克风、触摸、背光、网络和传感器基线，并完成 USB dual-role 与显示竞态修复 |
| `docs/current-latest-otg10-20261125.md` | 运行时 OTG/USB 现状（今天仍在更新） |
| `docs/mrr-config-snapshot-20261127.md` | 触控 / GPU devfreq / 调度的配置快照与定案 |
| `docs/display-panel-otm1901a-verified.md` | 显示链路收口：原生 OTM1901A 双 DSI，不是 simpledrm 转发 |
| `docs/microphone-mic4-verified-20261125.md` | 内置麦克风 mic4 实机验收 |
| `docs/restore-procedure.md` | 出问题时的唯一恢复流程（v2，启动链在 recovery FIT 里） |
| `docs/auto-brightness-20261127.md` | **自动亮度已启用**：SEE ALS → 用户态守护进程 → PowerDevil，登录即自启（v3） |
| `docs/camera-bringup-20261128.md` | **相机（CAMSS）现状与计划**：camss 被 bringup 层关掉、驱动未编、接线圈参抄错、icc 硬依赖；厂商真值与 v-cam1 计划 |
| `docs/consolidated-v2-20261129.md` | **整合版 consolidated-v2（权威）**：相机 DTB 移植到全绿基线 + 内核配置三项回 golden（SMB5/FASTRPC/F2FS）+ initramfs 用 golden 的 blank-support 背光模块 + 触摸总线补回 400 kHz，`out/arch-flash-consolidated-v2/`。附带熄屏/休眠等 rootfs 侧项的归属表 |
| `docs/consolidated-v1-20261129.md` | 整合版 v1（**已被 v2 取代**）：DTB 方向对，但 3 处载荷选择错误——复用相机线 initramfs（旧背光模块，熄屏不灭）、背光参数名 `max_level` vs `brightness_limit` 不匹配、内核配置只补了 SMB5 而漏了 FASTRPC/F2FS |

其余文档都是**过程记录**，可以按主题查，但不要拿它当"当前状态"。

---

## 1. 路线家族地图

项目实际跑过 11 条线，其中 3 条已死、1 条暂停、7 条在役。每个家族只标"当前权威"和"该埋的"。

| # | 家族 | 当前权威 | 状态 | 历史/作废 |
| --- | --- | --- | --- | --- |
| A | 启动链 UEFI / EDK2 / SimpleInit | `docs/uefi-line-standalone.md`（剥离后唯一入口：原理/结构/坑/边界）、`docs/uefi-port-notes.md`（坑全集）、`edk2-src/` | **历史/备选**（当前启动链＝recovery FIT，见 `restore-procedure.md`；本线只作 Windows ARM64 前置保留） | `uefi-menu-validation.md`、`recovery-audit-2026-11-10.md`、`recovery-failure-log.md`、`no-return-menu-desktop-fix.md` |
| B | 存储/分区/刷写/恢复 | `docs/restore-procedure.md`、`docs/backup-before-super-flash-20261126.md`、`docs/avb-disable.md`、`docs/rekey-arch-fit.md`、`docs/userdata-r8-uuid-fix-20261127.md` | 在役 | `linux-storage-validation.md`（含已弃用 24MiB 方案）、`port-loss-after-super-20261126.md`（结论未定） |
| C | Arch Linux 主线 | `docs/arch-latest-progress-20261127.md`、`docs/arch-real-device-verification.md`、`docs/image-drift-bake-20261127.md` | **在役（主线）** | `arch-phase1-implementation.md`（11-19 离线阶段） |
| D | 显示链路 | `docs/display-panel-otm1901a-verified.md`、`docs/display-sleepfix1-result.md`、`docs/apr-dsi-probe-warnings-20261126.md` | 已收口 | `gpu-trails-issue.md`、`gpu-desktop-validation.md`、`gpu-v23-validation.md`（前提失效，留作证据） |
| E | 触摸 / 输入 | `docs/i2c-touch-bus-400k-20261126.md`、`docs/resize-lag-diagnosis-20261127.md`、`docs/touch-first-desktop-20261126.md` | 在役（有未决项） | README 中 v11–v13 的"诊断轮询模块"段落 |
| F | 音频 / SoundWire 深挖（v70–v76） | `docs/v73b-boot-result.md`（声卡立起来）、`docs/v74f-t1-result.md`（干预否证）、`docs/audio-port-pause-status.md`（暂停记录） | **暂停** | v70–v76 其余 15 篇过程文档 |
| G | 音频 / TDM 扬声器（v88–v102） | `docs/audio-v102-final-config.md`、`docs/audio-v92-speaker-byte-map.md` | 在役 | `audio-v88-tdm-fix.md`、`audio-v89-tdm-backend.md`、`audio-v91`、`audio-v92-speaker-flash-record.md` |
| H | 音频 / 麦克风与当前基线 | `docs/microphone-mic4-verified-20261125.md`、`docs/audio-dual-sync6-primary-result.md`、`docs/smp2p13-flash-20261126.md`、`docs/audio-timer-recovery-20261126.md` | 在役 | `audio-otg-evidence-20261126.md`（自述 Superseded）、`rt8555-dual-sync6-result.md`（含更正） |
| I | 传感器 / 振动 | `docs/gravity-sensor-audit-20261118.md`（唯一承认"未证实"的一篇） | **未证实** | `gravity-sensor-v1/v2/v3`、`hall-gyro-v17`、`sensor-als-proximity-v13`、`sensor-proximity-v14/v15`、`vibration-v10/v11`、`pmic-hid-v16` |
| J | USB / 充电 / OTG | `docs/current-latest-otg10-20261125.md`、`docs/otg12-runtime-20261126.md`、`docs/power-suspend-serial-fix-20261126.md` | 部分在役（**未验收**） | `usb-gadget-v54-status.md`、`usb-charge-v1`、`usb-charge-safe-v2`、`usb3-peripheral-v3/v4`、`usb7-board-charger-and-boot-20261125.md`、`usb9-usb3-mmio-and-board-id-20261125.md`、`otg-fastcharge-progress-20261125.md` |
| K | 桌面 / 交互 / 稳定性 | `docs/touch-first-desktop-20261126.md`、`docs/desktop-beautify-20261126.md`、`docs/systemmonitor-fix-20261126.md`、`docs/lockscreen-regression-20261126.md`、`docs/sddm-vt-conflict-fix-20261126.md` | 在役 | `desktop-freeze-fix-20261125.md`（自述 Superseded）、`freeze-slpi-audit-20261126.md`、`current-issues-20261122.md` |
| L | Alpine 旧主线（×） | — | **已废弃** | `stable-v1-driver-summary.md`、`stable-v2-driver-audit.md`、`userdata-mount-fallback.md`、`linux-storage-validation.md`、`out/desktop-v2`、`out/desktop-v3` |
| M | 视频硬解 | `docs/video-decode-hw-bringup-20261127.md` | **已跑通且稳定**（1080p≈414fps / 13.8x，720p≈600fps；24 次全片无崩、帧数全齐）；根因是 EOS 空包 `packet_buffer=0xdeadb000` 触发固件断言，改 0 即解 | `video-decode-probe-20261126.md`（"不能硬解"已被推翻） |
| N | 相机 CAMSS | `docs/camera-bringup-20261128.md`、`docs/consolidated-v1-20261129.md`、厂商真值 `docs/vendor/kona-camera-sensor-mrr.dtsi` | **已出图，预览可跑（2026-11-29 12:32）**：后摄 S5K3L6（`/dev/video0`，4208x3120 SBGGR10，16,423,680 B/帧）+ 前摄 Hi846（`/dev/video6`，1280x720，1,152,000 B/帧）均能稳定出帧；`/root/cam-switch.sh front\|rear` 一条命令切换，冷启动与多轮往返全通过；`/root/prev.sh rear\|front` 用 waylandsink 全屏实时预览（后 25 fps / 前 82–90 fps）。**仍未收口**：后摄靠「PHY 上电后再 `cam-setup.sh` 复位一次」+ 驱动 `no_pm` 的临时顺序，未做进 `power_on`/`s_stream`；无真正 AE/AWB、后摄偏蓝、test pattern 未生效；前摄未限帧 | 根因已定：`0x0100` 是 8 位寄存器被 16 位写（§21）、`pBAA` 按 MIPI RAW10 解包（§22）；TITAN_TOP_GDSC / camcc PLL2 / CCI autosuspend 见 §22.25–22.27 |

---

## 2. 已被推翻的结论（引用旧文档前先看这里）

| # | 旧说法 | 现在成立的说法 | 出处 |
| --- | --- | --- | --- |
| 1 | GPU devfreq `upthreshold=25` 太低导致 305↔670 振荡 | 真因是 `polling_interval=10ms` 与 msm"唤醒即升频"共振；恢复内核默认 poll=50ms 后不再复现 | `mrr-config-snapshot-20261127.md` §3 |
| 2 | 屏幕由 simpledrm 转发 UEFI framebuffer，GPU 与 display 是两台 DRM 设备 | 原生 AUO OTM1901A 双 DSI 面板驱动，`separate_gpu_kms` 已改名废弃，跨设备扫描路径不存在 | `display-panel-otm1901a-verified.md` |
| 3 | GPU 拖尾/旧边框是 WC 分配与跨设备扫描问题 | 前提消失；但**"残影已消失"未做专项回归**，不能当验收结论 | `gpu-trails-issue.md` 前注 |
| 4 | 桌面冻结是 SLPI handover 残留 | 该因果链已被替换（Superseded） | `desktop-freeze-fix-20261125.md` 前注 |
| 5 | v30 kernel/DTB 基线是最新 | 已被 `mic4-smp2p13 + OTG12 + stable-v2` 基线取代 | `arch-latest-progress-20261127.md` |
| 6 | 音频/OTG 是同一故障 | 被 SMP2P13 history-reset 诊断取代 | `audio-otg-evidence-20261126.md` 前注 |
| 7 | v74 起帧"概率性失败 58.3%" | 撤回：计数守恒显示那 5 次是"窗口内短暂看到 bit0"，零净排空 | `v74d-e3a-frame-gen-irq.md` |
| 8 | v74-E "冷启后首次 resume 必定起帧失败" | 推翻 | `v74e-e3a2-dwell-alternation.md` |
| 9 | 24MiB 可写 home 的 patch 桌面方案可用 | 弃用；`candidate-v14` 禁止刷入 | `linux-storage-validation.md` |
| 10 | "音频内核 + 禁音频 DT"可作稳定性对照 | 该组合必现早期 RCU stall，测出来的是已知规律，不能用 | `audio-lessons-and-current-baseline.md` 第 7 条 |
| 11 | 触摸用"诊断轮询模块"是最终方案 | 已切纯中断驱动（GPIO39 / irq257）；后又踩到 vermagic 不匹配（`7.2.0+` vs `-dirty`） | `i2c-touch-bus-400k-20261126.md`、`arch-latest-progress-20261127.md` |
| 12 | GPU 频率是窗口缩放卡顿主因 | 锁 670MHz 重拖仍卡，排除；模糊特效也排除 | `resize-lag-diagnosis-20261127.md` |
| 13 | `borderSnapZone=10` 影响缩放热区 | 那是窗口吸边参数，与缩放热区无关；热区由装饰 `BorderSize` 决定 | 同上（KWin 源码 `input.cpp`） |
| 14 | Alpine 桌面是主线 | Arch 主线（`arch-v1` → desktop → 已刷入） | `arch-latest-progress-20261127.md` |

---

## 3. 仍未验证 / 开口项（写报告时别当成已完成）

- 视频硬解：**已跑通、稳定并固化**（华为签名固件 + 统一单文件 mdt 绕过 b19 的 -40；EOS 断言根因是空包 `packet_buffer=0xdeadb000`，改 0 后 24 次全片零崩、帧数全齐）。v5 模块已写入 `/lib/modules/7.2.0-g9814fb2a88ea-dirty/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko`（md5 `282339627a86ee08a52553edc10d6853`，原厂备份 `/root/qcom-iris.ko.orig-20261127b`），重启自加载；见 `video-decode-hw-bringup-20261127.md`
- USB3 / 快充 / OTG：**尚未验收**（README 头部、`usb7`）
- 锁屏 `Autolock=true` 的写入者仍未定位（只加了双保险）
- userdata 自动扩容未实现、无真机扩容验证（`linux-image-resize.md` §3）
- 重力/ALS/距离/振动：真实型号、地址、方向矩阵均未证实；但 **ALS 已能出数**（SEE `amsTCS37` → `/run/mrr-ssc-gravity/lux`），自动亮度用用户态守护进程实现，见 `auto-brightness-20261127.md`
- 自动亮度：`mrr-auto-brightness.service`（用户级，`WantedBy=default.target`）已 enable；登录即启动，kill -9 后 5 秒自动拉起（实测）；未做整晚/跨房间验收。KDE 原生不支持，传感器未注册成 IIO
- 触屏优先桌面改造：只做了配置读取 + 截图，**没有一次手指点击验收**
- "残影已消失"未做专项回归
- 窗口缩放：**未修复，仅收敛**。三条成因之外已排除 GPU 算力/驱动/触摸/模糊/三重缓冲；单步 16.2ms（小窗）→18.7ms（大窗）越过 60Hz 预算（`resize-lag-fix-record-20261127.md`、`resize-lag-diagnosis-20261127.md` §八）
- Windows ARM64 目标尚未开始

---

## 4. 文档全量清单（按家族，130 篇都在这里）

> 核对口径：`docs/` 下除本索引外的 **130 个文件**已逐条归类；成系列的过程文档以 `vXX-*.md`（N 篇）通配列出，篇数已计入。

### A. 启动链 / 总纲
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `uefi-line-standalone.md` | **权威·剥离** | UEFI 线的原理/结构/踩坑全集/与 recovery 线边界（2026-11-28） |
| `uefi-port-notes.md` | 历史·必读 | §1–21 全部坑与根因，接手先读 |
| `uefi-menu-validation.md` | 历史 | v18 按键驱动、模拟输入验证 |
| `recovery-audit-2026-11-10.md` | 历史 | 回退审查、96MiB boot 校验 |
| `recovery-failure-log.md` | 历史 | 回退失败案例 |
| `dualboot-mrr-w29.md` | 未执行 | 双系统启动方案审查，真机未写入 |
| `no-return-menu-desktop-fix.md` | 历史 | 去自动回退菜单后的桌面修复 |
| `linux-bringup-plan.md` | 历史 | 最早的 bring-up 计划 |
| `community-driver-reuse.md` | 历史 | 复用社区驱动的审计；GPU-only 部分已被后续取代 |
| `huawei-opensource-mrr-w29.md` | 事实 | 华为开源包核对的板级事实（面板 / 触控 / board id） |

### B. 存储 / 分区 / 刷写
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `restore-procedure.md` | **权威** | 唯一恢复流程 v2 |
| `backup-before-super-flash-20261126.md` | **权威** | 刷 super 前整机备份（含实测结论） |
| `avb-disable.md` | **权威** | 结论：这台机器不需要去 AVB |
| `rekey-arch-fit.md` | **权威** | 格式化 userdata 后重建 Arch 启动 FIT |
| `userdata-r8-uuid-fix-20261127.md` | **权威** | UUID 写入修复 |
| `port-loss-after-super-20261126.md` | 现状·未定 | super 刷写后端口丢失，根因未锁定 |
| `linux-storage-validation.md` | 历史 | 双系统存储验证；含已弃用的 24MiB 方案 |
| `linux-image-resize.md` | 手册 | 扩容手册，Phase 3 设备侧未实现 |
| `wsl-incremental-build.md` | 手册 | WSL 增量编译位置与缓存 |

### C. Arch 主线
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `arch-latest-progress-20261127.md` | **权威** | 最新全量刷机与首启自检 |
| `arch-real-device-verification.md` | **权威**（前注已更正） | 12 项真机验收 + 3 处缺陷 |
| `arch-phase1-implementation.md` | 历史 | Phase 0–3 离线交付阶段 |
| `arch-desktop-stage.md` | 设计·有效 | Weston 闸门与 Plasma 载荷的设计理由 |
| `image-drift-bake-20261127.md` | **权威** | 构建侧漂移固化（11-27） |
| `linux-architecture-audit-and-roadmap.md` | 路线 | 架构审计与实施路线 |
| `mrr-arch-v9-audio-and-peripherals.md` | 历史 | Arch v9 音频四槽 + 外设验证 |

### D. 显示
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `display-panel-otm1901a-verified.md` | **权威** | 原生 OTM1901A 双 DSI 收口；simpledrm 说法作废 |
| `display-sleepfix1-result.md` | **权威** | 息屏 / 背光 / 唤醒修复结果 |
| `apr-dsi-probe-warnings-20261126.md` | 现状 | APR 重复服务与 DSI PLL 警告，结论：无影响 |
| `gpu-trails-issue.md` | 历史·证据 | 三种内核补丁失败过程；前提已失效 |
| `gpu-desktop-validation.md` | 历史 | simpledrm 时代的 Mesa/桌面验证 |
| `gpu-v23-validation.md` | 历史 | A650 v23 硬件验证 |
| `video-decode-probe-20261126.md` | 历史 | 当时判断"不能硬解"（已被 11-27 推翻） |
| `video-decode-hw-bringup-20261127.md` | **权威·新** | 硬解跑通：签名固件、b19 -40 绕过、吞吐实测与 0xdeadbead 遗留 |

### E. 触摸 / 输入
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `i2c-touch-bus-400k-20261126.md` | **权威** | 触摸 I2C 100k→400k、GT7382 120Hz 上限 |
| `resize-lag-diagnosis-20261127.md` | **权威·新** | 缩放拖影三因叠加诊断（§八 为纠错后的定量数据） |
| `resize-lag-fix-record-20261127.md` | **权威·新** | 修复过程、GPU 驱动核查结论、踩坑清单；明确标注"未修复" |
| `touch-first-desktop-20261126.md` | 配置·未验收 | dp=物理像素÷2 的桌面尺寸改造，未做真机触控验收 |
| `.scratch/touch-rate/` | 源码 | 中断驱动源码 + 采样率实验脚本 |

### F. 音频 · SoundWire 深挖（v70–v76，暂停）
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `v73b-boot-result.md` | **结论** | 声卡立起来了（QRTR/PDR/APR/AFE/双 master 全通） |
| `v74f-t1-result.md` | **结论** | hclk 1ms 干预否证 → 该路线暂停 |
| `audio-port-pause-status.md` | **结论** | 阶段性暂停（不是整条路线失败） |
| `v70-q6afe-audit.md`、`v70-q6afe-vote.md`、`v71-protection-domain.md` | 过程 | Q6AFE vote 随机失败 → PDR 恢复 |
| `v72-adsp-ipc-audit.md`、`v72a1-qrtr-hello.md`、`v72a1b-*.md`（3 篇）、`v72b-*.md`（3 篇） | 过程 | QRTR HELLO 与 protection-domain 逐环打通 |
| `v73-preflight-audit.md`、`v73a-*.md`（2 篇）、`v73b-build-result.md`、`v73b-preflight-audit.md` | 过程 | machine driver 与 SoundWire 全链路 |
| `v74-open-result.md`、`v74a-control-routing-test.md`、`v74b-*.md`（2 篇）、`v74c-*.md`（3 篇） | 过程 | DPCM BE 发现、mixer 路由、SWRM FIFO 审计 |
| `v74d-*.md`（6 篇）、`v74e-*.md`（2 篇）、`v74f-preflash-audit.md`、`v74f-t1-hclk-settle-audit.md` | 过程 | 起帧 IRQ/FIFO/驻留时间，含两次自我更正 |
| `v75-swrm-resume-recovery-audit.md`、`v76-static-capture-route.md` | 过程 | 暂停前的最后两个候选 |

### G. 音频 · TDM 扬声器（v88–v102）
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `audio-v102-final-config.md` | **权威** | v102 最终配置与回归 |
| `audio-v92-speaker-byte-map.md` | **权威** | 扬声器字节偏移修复 |
| `audio-v88-tdm-fix.md`、`audio-v89-tdm-backend.md`、`audio-primary-speaker-v91.md`、`audio-v92-speaker-flash-record.md` | 过程 | TDM 后端逐步打通 |
| `audio-original-source-and-speaker-history.md` | 资料 | 原厂源码与扬声器修复索引 |

### H. 音频 · 麦克风与当前基线
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `microphone-mic4-verified-20261125.md` | **权威** | mic4 实机验收（早期 v84 非零 PCM 不算） |
| `audio-dual-sync6-primary-result.md` | **权威** | dual-sync6 修复与实机结果（含 UID 失误更正） |
| `smp2p13-flash-20261126.md` | **权威** | mic4-smp2p13 刷入验证，附"尚未解决" |
| `audio-timer-recovery-20261126.md` | 现状 | SMP2P13 音频停推现场与恢复；长期防复发未验证 |
| `audio-otg-evidence-20261126.md` | **已作废** | 自述被 SMP2P13 诊断取代 |
| `rt8555-dual-sync6-result.md` | 过程·含更正 | 双路同步候选验证 |
| `audio-v84-mic-final-and-speaker-start.md` | 过程 | mic 基线 + 扬声器起头 |
| `audio-root-cause.md`、`audio-mic-status.md`、`audio-v49-runtime.md`、`audio-v50-one-shot.md`、`audio-v57-design.md`、`audio-online-research.md` | 早期 | 11-12/13 的根因与网上方案核对 |
| `audio-lessons-and-current-baseline.md` | **名不副实** | 11-15 的"当前基线"，实为 v57 时代教训；只读其中"已排除方向" |
| `huawei-mrr-official-audio.dtsi` | 资料 | 原厂音频 dtsi |
| `radio-audio-bringup.md` | 过程 | radio + audio 打通（11-19） |

### I. 传感器 / 振动（未证实）
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `gravity-sensor-audit-20261118.md` | 审计 | 唯一明确写"型号/地址/IRQ/方向矩阵未证实" |
| `gravity-sensor-v1.md`、`gravity-sensor-v2.md`、`gravity-sensor-v3.md`、`hall-gyro-v17.md` | 过程 | 三次尝试，均未取得可信 XYZ |
| `sensor-als-proximity-v13.md`、`sensor-proximity-v14.md`、`sensor-proximity-v15.md` | 过程 | 距离/ALS 三次实验 |
| `vibration-v10-audit.md`、`vibration-v11-modfix.md` | 过程 | 振动器模块修复 |
| `pmic-hid-v16.md` | 过程 | PMIC/HID 模块 ABI 修复 |
| `auto-brightness-20261127.md` | **权威·新** | ALS 实测标定（0.0–217）+ 用户态守护进程实现与参数；KDE 6.8.3 无原生自动亮度 |

### J. USB / 充电 / OTG
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `current-latest-otg10-20261125.md` | **权威** | 当前运行时 OTG/USB 记录 |
| `otg12-runtime-20261126.md` | **权威** | OTG12 在 mic4-otg10 上的运行时修正 |
| `power-suspend-serial-fix-20261126.md` | **权威** | 自动挂起导致串口掉线的电源策略修复 |
| `usb7-board-charger-and-boot-20261125.md` | 过程 | 板级接线、旧方案冲突、恢复步骤 |
| `usb9-usb3-mmio-and-board-id-20261125.md` | 过程 | USB3 MMIO 与板 id |
| `usb-gadget-v54-status.md`、`usb-charge-v1.md`、`usb-charge-safe-v2.md`、`usb3-peripheral-v3.md`、`usb3-peripheral-v4.md`、`otg-fastcharge-progress-20261125.md` | 过程 | 未被最终基线采纳的中间候选 |

### K. 桌面 / 交互 / 稳定性
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `touch-first-desktop-20261126.md` | 配置·未验收 | 触屏优先尺寸改造 |
| `desktop-beautify-20261126.md` | 权威 | Kvantum/Ant-Dark 美化，可一条命令回退 |
| `systemmonitor-fix-20261126.md` | 权威 | System Monitor 红色 missing-sensors 修复 |
| `lockscreen-regression-20261126.md` | 权威 | 锁屏回归；第 6 节列未验证项 |
| `sddm-vt-conflict-fix-20261126.md` | 权威 | SDDM 与 getty 同 VT 冲突修复 |
| `s2idle-validation.md` | 现状 | 五个 sleep target 已 mask 的验证 |
| `desktop-freeze-fix-20261125.md` | **已作废** | 自述 Superseded diagnosis |
| `freeze-slpi-audit-20261126.md` | 审计 | 卡屏与 SLPI 重复通知审计 |
| `current-issues-20261122.md` | 历史 | 11-22 回归修复清单，已被后续覆盖 |
| `bluetooth-audio-20261125.md` | 现状 | 蓝牙音频恢复的实际修改 |

### L. Alpine 旧主线（已废弃）
| 文档 | 状态 | 一句话 |
| --- | --- | --- |
| `stable-v1-driver-summary.md` | 废弃 | "稳定功能汇总与 v1 基线"，Alpine 时代 |
| `stable-v2-driver-audit.md` | 废弃 | stable-v2 驱动聚合审计（initramfs 思路仍被 Arch 沿用） |
| `userdata-mount-fallback.md` | 废弃 | v37 的 RO + tmpfs overlay 回退 |
| `linux-storage-validation.md` | 历史 | 见 B 组 |

---

## 5. 体积现状（2026-11-30 清理后）

| 位置 | 体积 | 文件数 | 说明 |
| --- | --- | --- | --- |
| `out/` | **18.4 GB** | 177,165 | 58 个版本目录；`arch-flash-*` 只剩 2 个（v12 发布包 + v11 构建基线） |
| `out/arch-v1` | 7.2 GB | 26 | 当前 rootfs / 镜像产物，**保留** |
| `out/kernel-v90-primary` | 1.9 GB | 25,451 | 内核构建树，**保留**（增量编译依赖） |
| `out/opensource` | 1.8 GB | 145,386 | 华为开源包解包，**保留**（查资料） |
| `out/firmware-source` | 2.7 GB | 83 | 固件源，保留 |
| 根目录 `QCTool_ParReadback_*` | 16.5 GB | 177 | 一次 QCN 回读，**可归档** |
| 根目录 `*.7z` 线刷救砖包 | 4.9 GB | 1 | 救砖底线，**必须保留** |
| 根目录 `MRR-W29-W39_...opensource.tar.gz` | 553 MB | 1 | 原厂开源包，保留 |
| `.scratch/` | 2.2 GB | 7,793 | 根目录散文件 **1,796 个**；`i2c400-v2` 675 MB、`i2c400` 279 MB |
| `linux/` | 1.9 GB | 101,327 | 内核源码 |
| `build/` | 440 MB | 42,946 | 构建中间物 |
| `.tmp-mesa` / `.venv` / `tools` / `rea-install` | 281 / 28 / 518 / 221 MB | — | 工具链，保留 |

> 2026-11-30 的实际删除清单、v12 镜像补全与增量编译校验，见 `docs/cleanup-20261130.md`。

---

## 6. 归档方案（2026-11-30 已执行"删旧留新"部分）

原则：**先按"证据价值"分级，再按"可重建性"分级**。凡是能一条命令重建的（构建中间物、重复的内核拷贝），才允许清；凡是真机取回的证据（dmesg、寄存器快照、截图、logs），一律进 archive。

建议目录（新建，不移动现有 docs 以免断链）：

```
archive/
  2026-11-uefi/            # uefi-port-notes 配套的一次性脚本与镜像
  2026-11-alpine/          # stable-v1/v2、desktop-v2/v3、userdata-mount-fallback
  2026-11-audio-soundwire/ # v70–v76 全部过程文档与对应 out 包
  2026-11-audio-tdm/       # v88–v102
  2026-11-sensors/         # gravity/hall/als/proximity/vibration
  2026-11-gpu-legacy/      # gpu-trails / gpu-desktop-validation / v23
  out-snapshots/           # 按版本，只留 manifest.json + 与上一版的差异
```

分级建议：

1. **保留原样**：`out/arch-v1`、`out/kernel-v90-primary`、`out/arch-flash-latest-mic4-arch-uuidfix`、`out/restore-esp`、`out/backup-20261126`、`out/restore`、根目录 7z 救砖包与开源 tar.gz。
2. **压缩归档**：72 个 `arch-flash-*` 里除最新 3 个外，其余按"每个只留 manifest + DTB/Image 的 SHA"处理，原始包打 `tar.zst` 后移入 `archive/out-snapshots/`。预估 14.4 GB → 1.5–2 GB。
3. **可清理（需你点头）**：`out/_tmp`、`out/_inspect`、`out/research`、`out/edlrun*`、`out/verify`、`.scratch/i2c400*` 的重复原始包、`.scratch/www`。
4. **`.scratch` 散文件**：1,796 个根级文件按主题前缀（`gpu-*`、`ghost-*`、`probe-*`、`rz*.qml`）批量归入子目录，先列清单再动。

文档侧我**不建议移动**：README 和其他文档里有大量 `docs/xxx.md` 相对链接，移动会成批断链。替代做法是本文第 4 节的分组清单 + 每篇顶部加一行状态标记（`> 状态：历史 / 已作废（见 INDEX §2 #n）`）。要不要我批量加这行标记，你定。

---

## 7. 命名与写作约定（以后新文档照此办）

- 文件名：`<主题>-<YYYYMMDD>.md`，主题用英文短横线，不再出现 `vNN`（版本号写进正文）。
- 首行固定一行状态：`> 状态：权威 / 现状 / 历史 / 已作废（原因）/ 未验证`
- 任何"当前基线"类文档，标题里必须带日期；**标题写"current"而不带日期的，一律视为历史**（本项目已经踩过 `audio-lessons-and-current-baseline.md` 这个坑）。
- 推翻旧结论时，**不改旧文档正文**，在顶部加 `> 已推翻（见 INDEX §2 #n）`，新结论写进新文档。
- 实验类文档必须同时写：预登记判据、实测结果、是否否证。
