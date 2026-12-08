# MRR-W29 GPU 拖尾问题记录

> **⚠️ 历史记录，缺陷前提已不存在（2026-11-26 起）。**
> 本文所有现象都发生在 `modesetting + glamor + simpledrm/KMSRO` 这套配置下——
> 即 GPU 只有 render node、显示由 simpledrm 影子帧缓冲承担、两者跨设备扫描。
> 原生 AUO OTM1901A DSI 面板驱动上线后，GPU 与 display 合回同一个 DRM 设备
> （`separate_gpu_kms` 参数被改名废弃），**这条跨设备扫描路径已经不存在**。
>
> 保留本文是因为它记录了三种内核补丁的失败过程（WC 分配、arm64 WC 页准备、
> 上一帧 damage 重放），如果将来又出现拖尾，先看这里有没有重复走老路。
> 当前显示链路状态见 [显示链路收口记录](display-panel-otm1901a-verified.md) 第 7–8 节。

## 已复现现象

在 `modesetting + glamor + simpledrm/KMSRO` 桌面中拖动窗口，会看到旧窗口边框或
残影；松手后残影通常会自行消失，部分窗口比其他窗口明显，桌面同时有卡顿。纯
`fbdev` RAM 桌面稳定，因此问题出现在 GPU 渲染结果交给 simpledrm 的增量更新路径，
不是触控坐标或面板背光本身。

## 已有证据

1. Adreno 650 的渲染和 fence 测试通过，说明 GPU 初始化、固件和基本提交路径正常。
2. v23/v25 的 GPU-to-CPU 小尺寸读回测试通过，但较大的 KMSRO 窗口曾触发 A6xx CCU
   越界写（1000x750 的可见高度没有按 16x4 GMEM 粒度留出底部行）。这解释了部分
   窗口的显示异常，不能单凭小测试宣布桌面已修好。
3. Mesa 用户态的高度对齐 shim 和 v25 的 WC/缓存补丁消除了离线 scanout 测试的
   stale-pixel 失败，但真实桌面仍有拖尾。
4. v26 内核的“重放上一次 damage 矩形”没有改善用户现场，故不再作为修复方案。

## 当前修复候选

`patches/mesa/0001-freedreno-a6xx-kmsro-pad-height.patch` 保留，后续 Mesa 构建必须
包含它；它修复 A6xx KMSRO 分配的底部行对齐，避免 GPU 写出 BO。新增的
`scripts/xorg-simpledrm-atomic-damage.c` 是第二层诊断候选：仅在 Xorg 的 simpledrm
设备上、通过 `MRR_ATOMIC_FULL_DAMAGE=1` 清除 `FB_DAMAGE_CLIPS`，迫使 simpledrm
复制完整 shadow framebuffer，绕开固件部分 damage 更新留下旧边框的问题。它不会
修改内核、userdata 或 Android 分区。

`MRR_DESKTOP_RENDERER=gpu-full` 会启用该候选；需要先用
`scripts/stage-gpu-damage-shim.sh` 把共享库放入桌面 root。默认渲染器仍为 `fbdev`，
因此未验证前不会改变现有稳定桌面。

当前离线产物为 `out/gpu-damage-shim/desktop-overlay.tar.gz`（只含共享库和校验文件），
以及包含该库的 `out/desktop-v2-gpu-full.img.gz`（SHA-256 记录在同名 `.sha256` 文件）。
它们都不是 boot、patch 或 userdata 镜像，不能用 fastboot 刷写。

## 验证标准

- GPU dmesg 中不再出现 CCU translation fault；
- 1000x750、1001x751 和实际 Xfce 窗口测试均无 stale pixel；
- 连续拖动齿轮、文件夹和终端窗口，松手 3 秒后无旧边框，且卡顿明显下降；
- 失败时只切回 `MRR_DESKTOP_RENDERER=fbdev`，不需要恢复或重刷原厂镜像。

在以上标准全部通过前，候选不标记为可交付，也不刷入平板。

## 本轮状态（2026-11-12）

离线镜像已生成并通过 `e2fsck -fn`；压缩镜像的 SHA-256 为
`76c494de5046e06df23527bfe536223413c8393d888c81786ccd3eacf8f41c89`。
设备当前 USB 串口可读，但运行中的 initramfs 没有挂载桌面根目录，也没有 Xorg/Xfce
进程，因此本轮尚未进行真机拖动验证，也没有写入设备。

随后制作的 `candidate-v36-gpu-full-v18` 使用 v18 已验证 UEFI boot 和持久桌面启动链；
Fastboot 写入返回 OKAY。启动日志显示 `f2fs_mrr_userdata` 在 `/dev/sda41` 初始化
segment manager 时返回 `-117`，桌面镜像没有被挂载，Xorg 没有启动。该失败与 v36
GPU shim 无关；userdata 没有被格式化或写入，设备保留在 Linux shell 供后续先修复
userdata 挂载或改用 RAM 桌面测试。
# Current hardware status (v38)

On 2026-11-12 the v38 GPU userspace fix was tested on the MRR-W29. The Xfce
desktop starts and window trails are **clearly reduced**, but an occasional
ghost frame still remains after moving some windows. Keep v38 as the current
known-good desktop baseline while audio and microphone work continues; do not
replace this baseline with an audio-only image.

