# 窗口缩放拖影 / 卡顿 / 触摸抓不住 — 诊断记录（2026-11-27）

设备：Huawei MatePad Pro MRR-W29（Arch Linux ARM，内核 7.2.0-g9814fb2a88ea-dirty）
环境：KDE Plasma / KWin 6.8.3，面板 1600x2560@60，scale=2，OpenGL ES / freedreno FD650 / Mesa 26.2.7
症状（用户原话归纳）：

1. 拖窗口边沿缩放有**拖影**、**卡顿**；
2. **Firefox 最卡**；
3. 其他窗口（系统设置等）**不容易触发缩放**，且**拖到一半会断**。

结论：这不是一个 bug，是**三条独立成因叠加**，必须分开处理。

---

## 一、Firefox 缩放卡 = 客户端重建缓冲 + 无 swap 下的直接回收

### 实测数据

| 项目 | 数值 | 说明 |
| --- | --- | --- |
| Firefox 主进程 CPU | 均值 12.5 tick/0.3s，峰值 41 tick | 30 tick=满核 → 均值 ~42% 单核，**峰值 137% 单核** |
| KWin CPU | 均值 5.2 tick/0.3s，峰值 11 tick | ~17% 单核 |
| GPU 频率 | 311 次采样中 310 次 305MHz | GPU 全程没被拉起 |
| Firefox 家族 RSS | 2.7GB | 总内存 7.4GB，`free` 仅 316MB |
| swap / zram | **swap 0，zram 未加载**（swappiness=60 但无设备） | 无任何换出余量 |
| 内核回收计数 | `allocstall_normal=16`、`allocstall_movable=134`、`pgscan_direct=2785` | 已在分配路径上**直接回收**过上百次 |
| KWin RSS | 316MB | — |

### 机制

Wayland 下每变一次窗口尺寸，客户端要新建 **1600x2560x4B = 16.4MB** 的缓冲并整窗重绘；KWin 在拿到新 buffer 之前只能把**旧 buffer 拉伸**显示 → 这就是"拖影"。拖影长度 = 客户端落后时间。

Firefox 在 2x 下每次 resize 都走一遍全窗重绘 + 16MB 缓冲重建，而整机只剩 300MB 余量且**没有 swap**，分配直接落进 `direct reclaim`（实测 movable 方向 134 次停顿）→ 几十毫秒级顿挫。CPU 峰值 137% 单核就是这段开销，跟 GPU 频率无关（310/311 采样停在 305MHz）。

### 已做的对照

- 卸掉 blur 特效重拖：KWin 峰值仍 13 tick（模糊不是主因，已恢复加载）；
- `min_freq` 锁 670MHz 重拖：用户反馈"还是卡"（GPU 频率已排除，`min_freq` 已改回 305000000）；
- Dolphin / 系统设置对照：两进程全程 **0 tick**，KWin 只拉伸旧帧 → 轻客户端不会拖影，印证"客户端重绘量"是变量。

---

## 二、"不容易触发缩放" = KWin 触摸边框判定有两个硬门槛

依据：KWin 6.8.3 `src/input.cpp` 的 `DecorationEventFilter::touchDown`：

```cpp
if (seat->isTouchSequence()) return false;         // 屏幕上不能存在任何已建立的触摸序列
if (input()->touch()->decorationPressId() != -1) return true;
auto decoration = input()->touch()->decoration();  // 落点必须判在装饰边框上
if (!decoration) return false;
```

推论（三条都成立才起拖）：

1. **落点必须落在 KWin 画的装饰边框带内**。当前 `~/.config/kwinrc` 为
   `[org.kde.kdecoration2] BorderSize=Normal`（主题 Darkly），属四档里偏窄一档；
   平板上手指落点公差几十像素，一旦判进内容区就变成"点窗口"，不再抓边框。
2. **`seat->isTouchSequence()` 独占**：屏幕上只要已有手指（含托机器时掌根先触屏）建立了触摸序列，
   边框拖拽**直接 return false**，毫无反应 —— 这是"不灵敏"的硬原因。
3. **`decorationPressId` 单值**：只允许一个触点操作装饰，第二根手指落边框会被静默吞掉。

注意：`borderSnapZone=10` 是窗口吸边用的，**与缩放热区无关**，调它没用。

日志侧：本次开机 `journalctl` 中 `Could not touch down` / `no window under` / `SYN_DROPPED` 均为空。
KWin 只在 touchDown 找不到窗口时才 `qCCritical`，装饰判定为空是**静默返回**，所以日志为空既不能证实也不能否证第二条。

---

## 三、"拖到一半断" = touch cancel / 触点更换（待实测确认）

同一过滤器里 `touchMotion` 要求 `event->id` 与 `decorationPressId` 严格一致，不一致直接丢弃；
`TouchInputRedirection::cancel` 一旦被触发（libinput 认为序列取消，典型来源：`SYN_DROPPED`、触点 ID 变化），
整段拖拽立即结束且不会自动恢复。

### 触摸设备能力核对（当前健康）

- `B: PROP=2` → INPUT_PROP_DIRECT **已设**
- `B: EV=b` → SYN / KEY / ABS 齐
- `B: KEY` 含 **BTN_TOUCH**（`/proc/bus/input/devices` 从高位字打印，0x400 落在最高字=bit330）
- `ABS`：`ABS_X/Y`、`ABS_MT_SLOT`、`ABS_MT_TOUCH_MAJOR`、`ABS_MT_POSITION_X/Y`、`ABS_MT_TRACKING_ID`
- udev：`ID_INPUT_TOUCHSCREEN=1`，libinput 按触摸屏处理
- 设备名 `MRR-W29 GT7382 diagnostic touch`，i2c-13 @0x5d，纯中断（GPIO39 / irq 257），dmesg 无 i2c timeout/error

**唯一缺口：没有 `ABS_MT_PRESSURE`、没有 `ABS_MT_TOOL_TYPE`。**
后果是系统层拿不到压力/工具类型 → **无法做掌压抑制与接触面积过滤**，手掌压上来就等价于一次有效触摸，
正好把第二节第 2 条门槛打死。这与用户"感觉是底层问题"的判断吻合。

---

## 四、已排除（结论性）

| 方向 | 结论 | 依据 |
| --- | --- | --- |
| GPU 频率/算力 | 排除 | 305 与 670 帧率一致；锁 670 仍卡 |
| KWin 模糊特效 | 排除 | 卸载后峰值 13 tick 不变 |
| krohnkite 平铺脚本 | 排除 | `isScriptLoaded krohnkite` = false，未加载 |
| XWayland 拉伸 | 排除 | dolphin/systemsettings/firefox 均为原生 Wayland，无 libqxcb |
| "客户端不重绘" | 部分失效 | Dolphin 0 tick 成立；Firefox 场景客户端反而吃满 1.37 核 |
| devfreq 振荡（poll=10ms） | 已定案修复 | 见 `docs/mrr-config-snapshot-20261127.md` 第 3 节 |

---

## 五、下一步（等设备可操作时，按序做）

1. **验内存这条**：加 zram（zstd，512MB～1GB）后重拖 Firefox，看拖影是否明显缩短。
   若明显好转 → 第一节定案。改动可逆（`swapoff` 即撤）。
2. **验边框热区**：`BorderSize=Normal` → `Large`，`qdbus6 org.kde.KWin /KWin reconfigure` 热生效。
   若"不容易触发"好转 → 第二节第 1 条定案。仅改外观边框宽度，不动合成。
3. **验拖拽中断**：抓 `/dev/input/event3` 原始事件流（需 root），指令为拖边框，统计
   帧间隔 >25ms 次数、`ABS_MT_TRACKING_ID` 变化次数、相邻帧坐标跳变。
   有丢帧/跳变 → 第三节 定案，进第 4 步。
4. **驱动层补**：`mrr_gt7382` 增 `ABS_MT_PRESSURE` + `ABS_MT_TOOL_TYPE(BTN_TOOL_FINGER)`，加掌压阈值。
   需重编模块并重载，触摸设备会重置，做完要重启会话。
5. **Firefox 对照**：同窗口拖 `about:blank`。空页仍卡 → 缓冲/内存；空页顺 → 网页内容重排，只能从
   减少 Firefox 常驻（关标签/扩展）入手，调 KWin 无效。

风险提示：

- 第 1 项 zram 会占一点内存做压缩池，极小内存机型上反而可能抖动；建议 512MB 起。
- 第 2 项只改 `[org.kde.kdecoration2] BorderSize`，但会改变所有窗口外观边框宽度，可随时改回 Normal。
- 第 4 项重载模块会断开当前触摸，必须保证有 USB/键盘兜底或 SSH 通道（现有 SSH `mrr@192.168.1.123` 可用）。

---

## 六、可复现的采样方法（已跑过五轮）

设备侧后台采样落 CSV，用户手拖，再回读统计：

```bash
# 每 0.3s 采一次 kwin/firefox 的 jiffies 与 GPU cur_freq
for i in $(seq 1 800); do
  t=$SECONDS
  k=$(awk '{print $14+$15}' /proc/924/stat)
  f=$(awk '{print $14+$15}' /proc/15241/stat)
  g=$(cat /sys/class/devfreq/3d00000.gpu/cur_freq)
  echo "$t,$g,$k,$f" >> /tmp/perf6.csv
  sleep 0.3
done
```

换算：0.3s 窗口 30 tick = 满核。活动区间判定：`kwin+firefox >= 8 tick`。

设备侧现存数据文件：`/tmp/perf.csv`、`/tmp/perf2.csv`、`/tmp/perf3.csv`、`/tmp/perf4.csv`、`/tmp/perf6.csv`。

---

## 七、触点抓取脚本（第 3 步用，未执行）

`/tmp/tap3.py`（已拷到设备）：等第一次 `ABS_MT_TRACKING_ID >= 0`（最多 180s），随后录 20s 原始事件，
输出帧数、帧间隔 p50/p90/max、>25ms 次数、tracking_id 变化次数、坐标最大跳变。
运行需 root：`echo mrr | sudo -S -p '' python3 /tmp/tap3.py`，结果在 `/tmp/tap_out.txt`。

---

## 八、2026-11-27 21:25 复盘：先修正测量错误，再定位到"帧节奏"而不是"算力"

### 8.1 旧数据有 bug：KWin 采错了 pid

`pgrep -o kwin_wayland` 命中的是 **920**（`/usr/bin/kwin_wayland_wrapper`，comm 被截成 `kwin_wayland_wr`，总 CPU 仅 5 tick），
真正的合成器是 **924**（comm `kwin_wayland`，utime+stime 已 49,924 tick）。
凡是按 `pgrep -o kwin_wayland` 取的 pid 都是 wrapper，acc 数据（"KWin 20–40%→50–65%"、"KWin 峰值 13–15 tick"）需重测。
正确取法：遍历 `/proc/*/comm`，精确等于 `kwin_wayland`。

### 8.2 新基准：不用手指也能测（KWin 脚本 + QTimer）

KWin 脚本环境里有 `QTimer`（`typeof QTimer=function`，`setTimeout` 不存在），
所以可以用脚本以 16ms 周期自动改窗口 `frameGeometry`（±90px 正弦、180 步、3 秒），完全复现"拖边角缩放"的几何变化，
不依赖用户手感。脚本 `H:\matepad-linux\.scratch\resize-bench2.sh`（内含 JS，按 `resourceClass`/caption 选窗）。

实测（7 秒窗口，含 3 秒 bench）：

| 目标 | KWin CPU | 客户端 CPU | GPU | MemAvailable |
| --- | --- | --- | --- | --- |
| Dolphin（1340x860） | 20 tick ≈ 3% 单核 | 194 tick ≈ 30% 单核 | 305MHz 全程 | 2.0GB |
| Firefox 160（1080p 视频页） | 9 tick ≈ 1.4% 单核 | 44 tick ≈ 7% 单核 | 305MHz 全程 | 2.0GB |

→ **CPU 与 GPU 都没吃满**。所以"卡"不是算力问题，是**帧节奏/延迟**问题。旧的"客户端 0 tick"结论也因 pid/采样问题作废。

### 8.3 两条硬事实（新增）

1. **历史推断已撤销（2026-12-06）**：当时按“没有 GPU 进程、没看到 msm_dri.so”推断 Firefox 使用 SWGL，此判据不成立。新实测 Firefox 自身诊断确认硬件 WebRender/FD650，Mesa 驱动位于合并的 libgallium。见 `firefox-resize-investigation-20261206.md`，不要再据此强开 GPU 或原生合成。
   临时 profile 里写 `gfx.webrender.all=true` / `layers.acceleration.force-enabled=true` 也没有拉起 GPU 进程；
   release 构建里 `MOZ_LOG` 三个子进程日志文件都是 0 字节，拿不到 Decision Log。→ 这条路要更深（Marionette/自编译），暂缓。
2. **zram / zswap 都不可用**：`.config` 里 `# CONFIG_ZRAM is not set`、`# CONFIG_ZSWAP is not set`。要 zram 必须改内核配置重编 Image 刷 boot，属于用户明令避免的操作 → 放弃该路线。

### 8.4 新定位：16.8ms 恰好越过 16.67ms 预算 → 长期挂在动态三缓冲

- 面板 1600x2560@60 → 每帧预算 16.67ms；实测满屏合成 16.76–16.85ms，**每次都差一点点**。
- KWin 6.1 起有动态三缓冲：超预算时不降到 30fps，而是多用一块缓冲 → **恒常多约 1 帧延迟**。
- 三缓冲 + 合成器一帧 + 客户端一帧 ≈ 拖动内容落后手指 2–3 帧，视觉上就是"拖影 + 跟手差 + 偶发顿"。

### 8.5 KWin 6.8.3 实际存在的开关（从 `libkwin.so.6.8.3` 字符串实证，不是猜）

```
KWIN_DRM_DISABLE_TRIPLE_BUFFERING
KWIN_DRM_OVERRIDE_SAFETY_MARGIN
KWIN_DRM_PENDING_CONFIG_TIMEOUT
KWIN_DRM_NO_DIRECT_SCANOUT
KWIN_DRM_DISABLE_BUFFER_READABILITY
KWIN_DRM_FORCE_GL_FINISH_PRESENT
```

注：`LatencyPolicy`、`MaxFPS` 在 6.8.3 里**已不存在**（旧文档/网上教程里的这两项对本机无效，只有 `AllowTearing` 还在）。
`/sys/kernel/debug/dri/ae01000.display-controller/stall_reenable_time_us` 读数为 **0**，说明 msm 侧没有记录到 commit 停顿，问题不在 DRM 提交阻塞。

### 8.6 待验证（需要用户点头，因为要重启桌面会话）

```ini
# ~/.config/systemd/user/plasma-kwin_wayland.service.d/override.conf
[Service]
Environment=KWIN_DRM_DISABLE_TRIPLE_BUFFERING=1
```

`systemctl --user daemon-reload && systemctl --user restart plasma-kwin_wayland`
代价：当前所有图形应用退出（Firefox/终端会关，Firefox 下次启动恢复标签页）。
预期：延迟少约 1 帧、拖动更跟手；风险：若帧时间确实常态 >16.67ms，会掉到 30fps（那就改回，或改用 `KWIN_DRM_OVERRIDE_SAFETY_MARGIN` 给合成器多留余量）。

### 8.7 已执行：关掉三重缓冲（21:33）

```bash
# ~/.config/systemd/user/plasma-kwin_wayland.service.d/override.conf
[Service]
Environment=KWIN_DRM_DISABLE_TRIPLE_BUFFERING=1
systemctl --user daemon-reload && systemctl --user restart plasma-kwin_wayland
```

结果核对：
- 新 kwin pid 117094，`/proc/<pid>/environ` 里确认 `KWIN_DRM_DISABLE_TRIPLE_BUFFERING=1` 生效；
  `wayland-1` 套接字重建，plasmashell（117100）自动复活，spectacle 截屏正常 → 合成器健康，不是黑屏。
- 代价：重启瞬间所有图形客户端退出（Firefox/Dolphin/终端全关，Firefox 下次启动恢复标签页）。
  另有一个 polkit 弹窗 "System policy prevents control of network connections"，来自重启后网络组件重新初始化，点 Cancel 即可。

同一基准（Dolphin，±90px/180 步/3s）对比：

| 指标 | 三缓冲 ON（旧） | 三缓冲 OFF（新） |
| --- | --- | --- |
| KWin CPU（7s 窗口） | 20 tick ≈ 3% 单核 | 167 tick ≈ 26% 单核 |
| Dolphin CPU | 194 tick ≈ 30% | 618 tick ≈ 98% |
| GPU 频率 | 全程 305MHz | 305MHz 为主，偶发 670MHz |

解读：开关一关，KWin 不再"合并/丢步"，180 步每一步都真的下发 configure 并合成，客户端也就每一步都重绘。
所以旧状态下拖动时**大量中间帧被跳过**（这正是"跳、卡、拖影"的机制），新状态下每一步都跟手，代价是 CPU 占用显著上升。

结论：机制得到实证（不是猜）——旧状态确实在丢/合并拖拽帧。最终取舍交给手指：若觉得更跟手就保留；若重内容窗口（Firefox 视频页）反而更顿，就回退。

### 8.8 实测结果：手上"没变化" → 已回退（21:41）

用户拖动后反馈"卡，感觉没变化"，按约定立刻回退：删 drop-in → `daemon-reload` → 重启服务。
核对：新 kwin pid 120581，`environ` 里 `KWIN_DRM_DISABLE` 计数 **0**，服务 active，plasmashell 1 个，`wayland-1` 正常。
（回退同样会关掉所有图形应用，这是重启 KWin 的固有代价。）

### 8.9 三条环节逐一定量（21:45-21:50）

**① 触摸输入链路 —— 不是瓶颈**

抓 `/dev/input/event3`（GT7382 触摸）20 秒原始流（脚本 `.scratch/tapcap.py`）：

| 指标 | 数值 |
| --- | --- |
| SYN 帧数 | 1830 帧 / 20s |
| 帧间隔 | p50 **8.3ms**、p90 8.7ms、max 958.9ms（抬指/换触点造成，非连续拖动段）|
| 上报率 | **101 fps**（≈120Hz 控制器）|
| >25ms 空档 | 30 次（多在触摸起止）|

→ 触点本身 120Hz，输入链路没问题。

**② 合成器 —— 也不是瓶颈，但每步有固定成本**

自动基准（QTimer 16ms、180 步、±20~90px），按 bench 期间（约 3s）折算：

| 窗口 | 180 步耗时 | 折合步频 | KWin CPU | 客户端 CPU |
| --- | --- | --- | --- | --- |
| 400x300 小窗 | 2.91s | 61.9 步/s | 1.6s ≈ 54% 单核 | 3.6 tick/步级（低）|
| 1340x860 大窗 | 3.36s | 53.6 步/s | 1.6s ≈ 54% 单核 | 明显更高 |
| KWin 空闲 10s | — | — | **0 tick** | — |

→ KWin 每步约 9ms CPU，与窗口大小无关；客户端每步成本随面积增长。
**窗口装饰 A/B**（Darkly 164 tick vs Breeze 145 tick，同为 2.9s/180 步）：装饰只占约 12%，换主题不解决问题。
`borderSize` 在 Darkly/Breeze 下都是 0（主题推荐 None，改 `BorderSize` 配置无效，已试 Normal/Large/VeryLarge 都没变化）。

**③ 面板 —— 只有一个模式**

`kscreen-doctor -o`：`Modes: 1:1600x2560@60.00*!`，**没有其他模式可降**（Custom modes: None），
所以"降分辨率换流畅"这条路不成立（要自定义模式，等于改面板时序，风险高且用户禁止）。

### 8.10 结论（有证据的版本）

1. 输入 120Hz、合成器空闲 0%、GPU 未饱和 → **不是算力/输入/合成器配置问题**。
2. 真正的每次拖拽帧成本 = **客户端整窗重绘**（小窗约 7ms/步，大窗约 18ms/步）+ KWin 固定 9ms/步。
   折算下来大窗只有 ~53 步/s，且 Wayland 协议下合成器要等客户端提交新 buffer，期间只能拉伸旧帧
   → 这就是"拖影"的来源，属于**协议+客户端渲染的组合限制**，改 KWin 配置压不下去。
3. 面板只有 60Hz 一个模式、LCD 自身响应时间叠加，视觉上更放大"拖影"。

### 8.11 仍可做（未执行，按性价比排序）

1. **加 swap file 缓解内存抖动**：根盘（loop0/ext4）还有 4.6G 空闲，建 1.5G `/swapfile` + `swapon` 即可，
   不需要动内核（CONFIG_ZRAM 没开但 CONFIG_SWAP 开着）。目的：避免每次 16MB 缓冲分配落进 direct reclaim。
   风险：写入落在 eMMC 上，有磨损，建议 1~1.5G 且 swappiness 调低。
2. **让重负载窗口用 GPU 渲染**：Firefox 160 当前是纯软件 WebRender（无 GPU 进程），是"Firefox 最卡"的头号原因；
   需要深挖 blocklist/自编译，工作量大。
3. **使用方式**：大窗口尽量用平铺/贴边代替实时拖拽；小窗口（<600px）拖拽实测能到 62 步/s，手感明显更好。

### 8.12 教训（下次别再踩）

- `pgrep -o kwin_wayland` 会命中 wrapper(920)，必须用 `/proc/*/comm` 精确匹配。
- 不要用 `_NET_WM_SYNC` 时代的经验（MaxFPS/LatencyPolicy）套 KWin 6.8，这两个键在本机不存在。
- 重启 `plasma-kwin_wayland` 会杀掉所有图形客户端，任何"改环境变量"的实验都必须提前告知用户。

### 8.13 GPU 驱动来源核查（2026-11-27，用户提出"是不是驱动问题"）

- 内核侧：`modinfo msm` 返回 `(builtin)`，即 `msm`/`freedreno`(a6xx/a650) 来自自编内核 `7.2.0-g9814fb2a88ea-dirty`
  的 in-tree `drivers/gpu/drm/msm`，没有加载任何高通 kgsl 专有模块；面板驱动是自研
  `.scratch/panel-auo-otm1901a.c`（build_kernel.sh 拷入 `drivers/gpu/drm/panel/`）。
- 用户态：`mesa 1:26.2.7-1`，Arch Linux ARM 官方构建（builder+n1，2026-11-13），
  `/usr/lib/dri/msm_dri.so -> libdril_dri.so`；项目里的
  `patches/mesa/0001-freedreno-a6xx-kmsro-pad-height.patch` **仍未合入**。
- 固件：`/usr/lib/firmware/qcom/a650_sqe.fw`、`a650_gmu.bin` 均在位。
- 频率档位：305/400/441.6/490/525/587/670 MHz，simple_ondemand，polling 50ms。
- 真机完整性实测（60 步奇尺寸拖角缩放，height 每步 +奇数）：
  `dmesg` 里 CCU/translation fault/hang/reset 计数 **0 → 0**；
  `/sys/kernel/debug/dri/.../gpu` 里 ring0 `last-fence == retired-fence == 661778`（无未退休提交）；
  KWin journal 无 EGL/GL 报错。
- 结构差异：本机 DT 的 `gpu@3d00000` 节点没有 `interconnects`/`power-domains`（因此 msm 不做带宽投票），
  这是"能用但不完美"，不是故障；`dpu_crtc.c:627` 的 WARNING 是读 debugfs 触发的，与卡顿无关。
- 结论：驱动栈**来源清晰、关键件齐全、运行零故障**，不是拖影/卡顿根因。历史 CCU 越界那条
  （`gpu-desktop-validation.md`）属 KMSRO/renderonly 路径，当前原生 msm+DSI 不经过该分配函数，
  Mesa 补丁在此配置下即使合入也不起作用；`gpu-trails-issue.md` 三种内核补丁同样属前提已失效的老路。
  剩余可疑面收敛到 KWin 合成提交节奏与每次 resize 的缓冲重分配，不再在驱动上耗时间。
