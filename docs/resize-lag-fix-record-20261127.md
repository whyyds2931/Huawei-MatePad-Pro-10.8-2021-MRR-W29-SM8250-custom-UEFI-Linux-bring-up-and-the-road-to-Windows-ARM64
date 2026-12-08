# 窗口缩放拖影 / 卡顿 —— 修复过程与问题记录（2026-11-27）

> 2026-12-05 更新：本页是历史诊断。新的前台实测发现 Darkly **应用控件样式**
> 的 CPU 绘制开销，改用 Breeze 后原 Dolphin 的尺寸更新从约 4.9 次/秒提高到
> 32 次/秒。旧脚本的定时器步数不等于实际画面更新，旧主题对比只改了窗口装饰。
> 当前证据、修复范围和验收状态见 [最新修复记录](resize-lag-fix-20261205.md)。

设备：Huawei MatePad Pro MRR-W29，Arch Linux ARM，内核 `7.2.0-g9814fb2a88ea-dirty`
桌面：KDE Plasma / KWin 6.8.3，面板 1600x2560@60，scale=2，OpenGL ES / freedreno FD650 / Mesa 26.2.7

**当前状态：未修复。** 根因已收敛到"缩放这条路径的单步往返耗时刚好越过 60Hz 一帧预算"，
GPU 算力、GPU 驱动、内存容量、触摸采样、模糊特效、三重缓冲均已用数据排除。
本文件记录做过什么、测到什么、为什么排除，以及本轮踩过的坑，供下一轮直接从结论接着做。

---

## 一、现象（用户视角）

1. 拖窗口边角缩放有**拖影**（旧边框/旧内容还在屏幕上多停一会儿）和**卡顿**；
2. **大窗口比小窗口明显**，Firefox 最严重；
3. 部分窗口"拖到一半会断"（触摸侧另有成因，见 `resize-lag-diagnosis-20261127.md` §二）。

## 二、测量基线（可复跑）

自动化代替手指：KWin 脚本（`/tmp/resize-bench2.sh`，脚本内含 JS）以 16ms 周期改 `frameGeometry`，
±90px、180 步、约 3s 正弦，模拟拖角缩放。每 100ms 采一次：

| 指标 | 来源 | 用途 |
| --- | --- | --- |
| 步/秒 | 脚本 180 步 / 实际耗时 | 单步耗时 = 1/步速 |
| KWin CPU tick | `/proc/<kwin_wayland>/stat` 的 utime+stime | 合成器开销 |
| 客户端 CPU tick | `/proc/<client>/stat` | 客户端重绘开销 |
| GPU 频率 | `/sys/class/devfreq/3d00000.gpu/cur_freq` | 判断是否被压满 |

## 三、过程时间线（假设 → 实测 → 结论）

| # | 假设 / 动作 | 实测 | 结论 |
| --- | --- | --- | --- |
| 1 | 触摸采样率太低，跟不上 | `/dev/input/event3`（GT7382）20s 原始流：SYN 1830 帧，p50 8.3ms、p90 8.7ms，≈101fps（120Hz 控制器）；>25ms 空档仅 30 次且多在抬指 | **排除**（输入不是瓶颈） |
| 2 | 合成器一直在忙、算力不足 | 静止 10s → KWin **0 tick**（damage 驱动）；拖拽时 KWin 1.6s/3s ≈ 54% 单核 | 不是常驻占用，只在尺寸变化时爆 |
| 3 | 小窗与大窗差在算力 | 400x300：180 步 2.91s ≈ **61.9 步/s（16.2ms/步）**；1340x860：3.36s ≈ **53.6 步/s（18.7ms/步）** | 成本随面积涨，大窗越过 16.67ms 预算 |
| 4 | 客户端几乎不干活，是 KWin 慢 | 纠正 pid 后：大窗时 Dolphin 客户端 ≈ **81% 单核** | 客户端重排也是大头（早期"Dolphin 0 tick"是错 pid 得出的，已作废） |
| 5 | GPU 频率低导致卡 | 采样 310/311 次停在 **305MHz**；曾锁 670MHz 重拖，用户反馈"还是卡" | **排除**（GPU 未被压满） |
| 6 | 三重缓冲在藏帧/丢帧 | 加 `KWIN_DRM_DISABLE_TRIPLE_BUFFERING=1` 重启 KWin：KWin 20→167 tick、客户端 194→618 tick（CPU 抬了约 8 倍） | 用户主观"**没变化**"；CPU 涨 8 倍却无感 → 说明**合成器吞吐不是闸门**，已回退 |
| 7 | 窗口装饰太重 | Darkly 164 tick vs Breeze 145 tick（同基准 2.9s/180 步） | 只占约 12%，换主题不解决 |
| 8 | 边角热区窄是 `BorderSize` 造成 | Darkly/Breeze 的 `supportInformation` 都报 `borderSize: 0`（主题推荐 None）；改 Normal/Large/VeryLarge 均无效 | 配置改不动，另找途径 |
| 9 | 模糊特效拖后腿 | 卸载 blur 后 KWin 峰值 tick 不变（早期数据，pid 纠正前采集，属弱证据） | 曾判"非主因"，未在干净基线上复测 |
| 10 | GPU 驱动本身有缺陷 | 见第四节 | **排除** |
| 11 | 内存 8G 不够 / 回收卡顿 | Firefox 开着时 available ≈ 1.99GB、swap 0；内核 `allocstall_movable=134`、`pgscan_direct=2785`；Firefox 家族 RSS 2.7GB | 容量够用，但**无 swap 时分配会落进 direct reclaim**，是尖峰放大器，不是主线 |
| 12 | 降分辨率换流畅 | `kscreen-doctor -o` 只有 `1600x2560@60` 一个模式，Custom modes: None | 无退路 |

## 四、GPU 驱动核查（2026-11-27，用户提出"是不是驱动问题"）

- **来源**：`modinfo msm` 返回 `(builtin)` —— msm / freedreno(a6xx,a650) 是自编内核的 in-tree 代码，
  没有加载任何高通 kgsl 专有模块；面板是自研 `panel-auo-otm1901a.c`（构建时拷入 `drivers/gpu/drm/panel/`）。
- **用户态**：`mesa 1:26.2.7-1`（Arch Linux ARM 官方构建，2026-11-13），`msm_dri.so -> libdril_dri.so`；
  `patches/mesa/0001-freedreno-a6xx-kmsro-pad-height.patch` **仍未合入**。
- **固件**：`a650_sqe.fw`、`a650_gmu.bin` 均在位。
- **频点**：305 / 400 / 441.6 / 490 / 525 / 587 / 670 MHz，simple_ondemand，polling 50ms。
- **真机完整性**：60 步奇尺寸拖角缩放期间，dmesg 里 CCU / translation fault / GPU hang / reset 计数 **0 → 0**；
  ring0 `last-fence == retired-fence == 661778`（无未退休提交）；KWin journal 无 EGL/GL 报错。
- **结构差异**：本机 DT 的 `gpu@3d00000` 没有 `interconnects` / `power-domains`，msm 因此不做带宽投票；
  `dpu_crtc.c:627` 那条 WARNING 是读 debugfs 触发的，与卡顿无关。
- **历史坑为什么不再适用**：`gpu-desktop-validation.md` 里的 CCU 越界（1000x750 / BO 3026944 字节 / 越界地址
  `0x101512e80`）发生在 `renderonly_scanout_for_resource`，即 simpledrm/KMSRO 跨设备扫描路径；
  现在 GPU 与显示是同一个 DRM 设备，不走这个函数。`gpu-trails-issue.md` 的三种内核补丁同理属前提失效。

## 五、当前判断（尚未验证成修复）

单步成本 = **配置往返 + 客户端全窗重排重绘 + 新缓冲分配/导入 + 合成（含模糊）**，
全部串在同一条路径上；屏幕只给 16.67ms：

- 小窗 16.2ms —— 刚好卡在预算内侧；
- 大窗 18.7ms —— 每步超 2ms，就是每步掉一帧，表现为旧缓冲被拉伸的"拖影"。

关键旁证：关三重缓冲把 KWin/客户端 CPU 抬高约 8 倍，用户仍"没变化"。
所以**不是"算力不够画一帧"，而是这条串行往返的等待**（客户端产出新缓冲 + 同步 ack），
合成器多做或少做工作都改变不了观感。

## 六、还能试的（按代价，均未执行）

1. **拖拽时只显示外框**（KDE 的 outline 缩放模式）：直接绕过"实时重绘内容"，最可能一次性解决手感，代价是无实时预览。
2. **加 1.5G swapfile + swappiness=20**（根盘还有 4.6G 空）：削掉 Firefox 场景的 direct reclaim 尖峰；不动内核。
3. **Firefox 走 GPU 渲染**：当前 Firefox 160 无 GPU 进程（纯软件 WebRender），是"Firefox 最卡"的头号原因；需要深挖 blocklist 或自编译，工作量大。
4. 干净基线上重测"关 blur"（早期那条数据不可信）。

不做：zram（内核未开 `CONFIG_ZRAM/ZSWAP`，要重编 Image）、降分辨率（面板只有一个模式）。

## 七、遇到的问题（踩坑清单）

**测量类**

1. `pgrep -o kwin_wayland` 命中的是 `kwin_wayland_wrapper`（pid 920，累计仅 5 tick），
   真正的合成器是 924 / 120581 / 121582。**早期所有"客户端 0 tick""KWin 5 tick"结论全部作废**，
   正确做法是遍历 `/proc/*/comm` 精确匹配 `kwin_wayland`。
2. "KWin 空闲 0 tick"只能说明 damage 驱动省电，**不能**用来推"性能有富余"。
3. 脚本 16ms 定时器在 2.91s 内只跑完 180 步（61.9/s），说明主线程被占住 ——
   步速才是判据，不能看定时器设定值。
4. 合成器开关的"改善"要落到**步速/主观手感**上；只看 CPU tick 会被误导（关三重缓冲就是典型）。

**工具类**

5. KWin 脚本环境**没有** `setTimeout`、也没有 `Qt`，只有 `QTimer`（`interval` + `timeout.connect`）。
6. 本机**没有 perf，也没有 ftrace**（`/sys/kernel/tracing/events/drm/` 不存在）→ 无法用 DRM tracepoint 计帧。
7. devfreq 没有 `load` 文件，`/sys/class/kgsl` 不存在（mainline 无 kgsl）→ **读不到 GPU 占用率**。
8. Firefox 160 release 的 `MOZ_LOG`（`GFX:5` 等）输出文件 0 字节，日志路径不可靠；
   `greprefs` 里根本没有 `gfx.webrender.all` / `layers.acceleration.force-enabled`，临时 profile 强写也无效。
9. `spectacle -b -n -o /tmp/desk.png` 之后**不能**把 `ls -l` 输出追加进同一文件，会把 PNG 写坏；
   交付前要用 `ffmpeg -vf scale=760:-1` 压成 JPEG 再读。

**环境类**

10. `sudo` 与 heredoc 冲突：`ssh ... 'bash -s'` 会吃掉 sudo 的 stdin，必须写
    `SUDO(){ echo mrr | sudo -S -p '' "$@"; }`。
11. Windows 侧 `Set-Content` 写出的脚本是 CRLF，设备上要先 `sed -i "s/\r$//"`。
12. 多层引号（Windows → wsl → ssh → bash）极易崩，稳妥做法是本地写 `push-xxx.sh` 封装 `H='ssh ...'`，
    再 `wsl bash push-xxx.sh`。
13. 重启 `plasma-kwin_wayland` 会**杀掉所有图形应用**（Firefox、终端）；任何改环境变量的实验都要先告知用户，
    并提前准备好回退凭证（新 pid、environ 变量计数、服务状态、截图）。
14. 退出实验要留证据：删 drop-in → `daemon-reload` → restart，确认新 pid、`systemctl --user is-active`、
    `wayland-1` 重建、`plasmashell` 存活。本次已完成回退（pid 120581 → 121582 期间变量计数 0）。

**平台限制类**

15. `MaxFPS` / `LatencyPolicy` 在 KWin 6.8.3 **已不存在**（对 `/usr/lib/libkwin.so.6.8.3` 做过字符串实证），
    老的 X11 调参经验不能用。真实可用的是 `KWIN_DRM_DISABLE_TRIPLE_BUFFERING`、`KWIN_DRM_OVERRIDE_SAFETY_MARGIN`、
    `KWIN_DRM_PENDING_CONFIG_TIMEOUT`、`KWIN_DRM_NO_DIRECT_SCANOUT`、`KWIN_DRM_FORCE_GL_FINISH_PRESENT` 等。
16. `BorderSize` 改了不生效：Darkly/Breeze 都报 `borderSize: 0`（推荐 None），配置层改不动。
17. 面板只有 `1600x2560@60`，`Custom modes: None`，不能靠降分辨率换流畅。
18. 内核 `.config` 里 `# CONFIG_ZRAM is not set`、`# CONFIG_ZSWAP is not set`；开 zram 必须重编 Image，
    与"不刷机"约束冲突，已放弃。

## 八、复跑入口

- 基准：`H:\matepad-linux\.scratch\resize-bench2.sh` → 投到设备 `/tmp/resize-bench2.sh`，
  用法 `bash /tmp/resize-bench2.sh <窗口关键字> /tmp/bench.csv`。
- 驱动核查：`H:\matepad-linux\.scratch\gpu-audit.sh`、`gpu-oddstress.sh`（60 步奇尺寸 + fault 计数）。
- 触摸抓包：`H:\matepad-linux\.scratch\tapcap.py`（设备 `/tmp/tapcap.py`，root 后台跑，日志 `/tmp/tapcap.log`）。
- 截屏：`H:\matepad-linux\.scratch\shot.sh`（spectacle + ffmpeg 压缩）。
- 详细测量与 §8.x 数据表：`resize-lag-diagnosis-20261127.md`。

## 九、交付边界（别说过头）

- 本问题**没有修复**，只是把范围收敛到"单步往返越过 16.7ms 预算"。
- 任何"改完就好了"的结论都必须有**步速 + 主观手感**双证据；只有编译通过或 CPU 数字变化都不算。
- 历史文档里"残影已消失""Mesa 补丁能修好拖尾"都不能当作当前结论引用。
