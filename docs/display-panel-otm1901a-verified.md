# 显示链路收口：原生 AUO OTM1901A 面板 — 2026-11-26

## 0. 为什么要单独写这一份

这套仓库里关于「屏幕怎么出图」的叙述存在两代互相矛盾的版本，而且**没有一份文档
记录过换代这件事**，结果是把后来接手的人（包括 AI 助手）引向错误结论：

| 文档 | 写的什么 | 实际 |
|---|---|---|
| `README.md` 主体（2026-11-11 状态） | "首版使用 UEFI 提供的 framebuffer" | 早已不用 |
| `docs/arch-desktop-stage.md` | "`simpledrm` 是唯一的 KMS 设备，提供 connector" | 只在 11-20 之前成立 |
| `docs/arch-real-device-verification.md:562`（11-20） | "显示仍是 `simpledrmdrmfb`" | 当时正确，之后变了 |
| `docs/gpu-trails-issue.md`（11-12） | 残影是 simpledrm/KMSRO 跨设备缺陷 | 路径已被移除 |
| 运行态（11-26） | 无人记录 | `card1-DSI-1`，原生面板驱动 |

2026-11-26 一次对话中，就因为这些文档，得出了"面板驱动在 DT 里关着、屏幕还走
simpledrm"的错误判断，并把它写进了进度汇报。本文的目的就是把事实固定下来，
以后再有人问"屏幕驱动修好没有"，只有一个地方需要看。

## 1. 结论

**屏幕链路不是 simpledrm 转发，是原生 MIPI-DSI 面板驱动。**

- 面板：AUO OTM1901A，10.8 英寸，**1600×2560 视频模式**，双 DSI 绑定（bonded dual-DSI），
  每条 link **4 lane**，RGB888；
- 驱动：`panel-auo-otm1901a.c`，`compatible = "auo,otm1901a-mrr-w29"`，自研，源码在
  `.scratch/panel-auo-otm1901a.c`，由 `scripts/build_kernel.sh:56` 调
  `.scratch/apply-otm1901a.sh` 注入内核树；
- 显示控制器：`mdss` / `mdss_dsi0` / `mdss_dsi1` 全部 `okay`，PHY 时序取自华为 ABL
  寄存器 dump，不是 mainline 公式推导；
- 运行态 connector 是 **`card1-DSI-1`**，`dpms=On`；
- GPU（Freedreno FD650）与 display **在同一个 DRM 设备上**，不存在跨设备扫描。

## 2. 事实矩阵

| 组件 | 实现 | 证据位置 |
|---|---|---|
| 面板节点 | `display_panel: panel@0`，`compatible = "auo,otm1901a-mrr-w29"`，TE 中断、reset GPIO75、五路电源轨 | `dts/...-common.dtsi:849` |
| 面板启用 | `&display_panel { status = "okay"; }` | `dts/...-gravity-v10-radios.dts:71` |
| DSI 控制器 | `&mdss_dsi0/dsi1 { status = "okay"; }`、`&dispcc`、`&refgen` | 同上 :72,:73,:118,:119 |
| PHY 时序 | `qcom,otm1901a-phy-timings` / `-phy-lane`，14+6 字节寄存器值 | 同上 :87–:102 |
| 数据 lane | `data-lanes = <0 1 2 3>`，覆盖 common dtsi 的 2-lane | 同上 :112–:117 |
| 面板驱动 | prepare / enable / disable / unprepare / get_modes | `.scratch/panel-auo-otm1901a.c` |
| 背光 | RT8555 ×2（I²C-2 与 I²C-11，均 `0x31`） | `out/mic4-smp2p13/STATUS.txt`、`docs/current-issues-20261122.md` |
| 刷机 DTB | `mic4-otg10.dtb`（135,597 B），源 `out/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dtb` | `out/mic4-smp2p13/`、`scripts/package-stable-v2-drivers.sh:13` |

## 3. DTS 分层：主 DTS 里为什么写着 `disabled`

这是最容易踩的一个坑。`dts/sm8250-huawei-mrr-w29.dts` 里 `&display_panel` 是
`status = "disabled"`，很多判断就是看到这一行下的结论。但**这个文件不在刷机链的顶层**。

实际包含关系：

```
sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dts   ← 刷机顶层
└── ...-v10-vibrator.dts
    └── ...-gravity-v1.dts
        └── ...-capture-primary-speaker-v91.dts
            └── ...
                └── sm8250-huawei-mrr-w29-gpu-audio.dts
                    └── sm8250-huawei-mrr-w29-bringup.dts   ← 保守 bring-up 层
                        └── sm8250-huawei-mrr-w29.dts        ← 板级地基
                            └── sm8250-huawei-mrr-w29-common.dtsi
```

设计意图是**自下而上逐层解锁**：地基层把 panel / mdss / GPU / DSP / 音频全部关掉，
只留可观测的 framebuffer/UFS/USB/按键；每一层聚合 DTS 按已验证进度打开一项。
`v10-radios.dts:55` 的注释写得很明确：

> the inherited bring-up layer disables mdss + panel and relies on
> simple-framebuffer. Re-enable both here, in the compiled top-level DTS,
> so this override comes after every included layer (last write wins).

所以 `disabled` 是**分层基线**，不是"功能没做"。（该文件里那段
"keep the panel disabled until a native DRM panel binding is added" 的注释已过时，
2026-11-26 一并改掉。）

## 4. PHY 时序为什么必须抄 ABL

`v10-radios.dts:74–:95` 记录了 20 个 DSI PHY 寄存器的值，全部来自华为 ABL 在
"能正常出图"状态下的寄存器 dump：

```
TIMING_CTRL_1..8  = clk_zero=0x20 clk_prepare=0x08 clk_trail=0x08
                    hs_exit=0x24 hs_zero=0x23 hs_prepare=0x08
                    hs_trail=0x08 hs_rqst=0x08
TIMING_CTRL_12..13 = clk_pre=0x1c clk_post=0x18
lane: vreg_ctrl_0=0x53 vreg_ctrl_1=0x5c rescode_top=0x3d
      rescode_bot=0x39 rbuf_ctrl=0x01 ctrl3=0x04
```

注释里写了一句关键结论：**mainline 的公式值和厂商 1080p blob 都会让面板黑屏**。
这块面板对 PHY 时序极其敏感，任何"按公式重算"的改动都必须有回退。

另外两条同样来自硬件事实的约束：

- **每条 link 4 lane**。厂商配置 `PanelLane0..Lane3State=1`、bootloader `DSI_CTRL`
  也启用了 LANE0..3。沿用 common dtsi 的 2-lane 会让每侧两条 lane 静默，
  DDIC 永远锁不上帧，表现为黑屏；
- **HS clock lane 必须持续运行**。驱动 `mode_flags` 用
  `VIDEO | VIDEO_BURST | LPM`，刻意不带 `CLOCK_NON_CONTINUOUS`——该 DDIC 无法
  锁定到行间停时钟的模式。

## 5. 面板驱动的四个状态机

源码 `.scratch/panel-auo-otm1901a.c`，几个反直觉但必须保留的点：

### `prepare()`（:62）
只做两件事：`regulator_enable(vddio)`、`gpiod_set_value(reset, 1)`（**保持释放**），
然后 `msleep(45)`。

> 关键：**不给 reset 打脉冲**。华为 ABL 在 handoff 之前已经把 DDIC 上电并初始化过，
> 重新拉 reset 会清掉那个状态，而 mainline 手里没有可用的 DCS 初始化序列，
> 面板会直接黑掉回不来。注释原话："This was confirmed working with 4 lanes:
> the DDIC stays in its display state and simply locks onto our stream."

### `enable()`（:98）
标准视频模式唤醒：双链路各发 `0x11`（exit sleep）→ `msleep(120)` → 各发 `0x29`
（display on）→ `msleep(20)`。

**这两条 DCS 不能省**：不发的话 DDIC 停在前一次 handoff 的 sleep 态，屏幕全黑。
而早期的 DCS **读**操作被删掉了——这块 DDIC 对读命令从不回应，只会刷 link timeout。

### `disable()`（:119）
`0x28`（display off）→ `msleep(20)` → `0x10`（sleep in），双链路都发。

这是 2026-11-22 修掉"背光亮着但没画面"的改动。之前的 `disable()` 是空的，
DPMS off 后 DDIC 画面冻在最后一帧、背光还亮着，看上去像"屏幕没关"。

### `unprepare()`（:149）
**什么都不做**，注释一行：`keep panel powered for reliable wake`。

这是刻意的取舍。DPMS 的 `unprepare()` 阶段如果拉低 reset、关掉 vddio，
下一次唤醒就要赌一次 DSI 交易能不能成功（面板黑屏但串口还活着，就是这个症状）。
现在的做法是：**只让合成器停/启视频流，不动供电**。代价是待机功耗偏高，
但换来了可靠的唤醒。详见 `docs/current-issues-20261122.md`「屏幕偶发无法唤醒」。

## 6. 背光

- 实测亮度芯片是**两颗 RT8555**（I²C-2 与 I²C-11，地址均为 `0x31`），
  不是 KTZ8866。KTZ8866 在 DT 里被禁用但保留 phandle 供 panel 引用；
- 真机验证路径 `74 → 37 → 74`（`docs/current-issues-20261122.md`）；
- 驱动通过 `p->panel.backlight = devm_of_find_backlight(dev)` 绑定外部背光，
  probe 阶段 rt8555 若未就绪会 `-EPROBE_DEFER`；DPMS-off 时
  `backlight_get_brightness()==0` 会真正 power-down RT8555，不只是改缓存值；
- sysfs 节点：`/sys/class/backlight/mrr_rt8555_diag/{brightness,bl_power}`，
  唤醒后实测 `bl_power=0`、亮度回到 165。

**已知过时注释**：`panel-auo-otm1901a.c` 文件头仍写
"Backlight and LCD bias are provided by an external KTZ8866"，这是 11-22 之前的
认知。驱动逻辑不看这块，但读代码时别被带偏。

## 7. 单 DRM 设备：`separate_gpu_kms` 被改名废弃

`apply-otm1901a.sh:72–:93` 对一个看起来无关的参数动了手：

```c
/* Renamed so the legacy "msm.separate_gpu_kms=1" boot arg no longer binds:
 * with the DSI panel up we want GPU and display on one DRM device again
 * (the default), otherwise kwin has no render node on the KMS card and
 * falls back to software rendering. */
module_param_named(separate_gpu_kms_legacy, separate_gpu_kms, bool, 0400);
```

改名的意思是：历史启动参数 `msm.separate_gpu_kms=1` 从此**静默失效**，
msm 回到默认行为——GPU 和 display 属于同一个 DRM 设备。

这一步是整条链路的分水岭：

- **改之前**：display 在 simpledrm 上，GPU 只有 render node，Freedreno 渲染完
  必须把 buffer 交给 simpledrm 的影子帧缓冲做跨设备扫描（KMSRO 路径）。
  这条路径在 Xorg 下稳定留残影，试过三条内核补丁都没修好；
- **改之后**：msm 自己就是 KMS 设备，Freedreno 直接 scanout 到 DSI。
  **跨设备搬运这个动作在结构上不存在了**。

顺带解决了另一个症状：KWin 在 KMS card 上找不到 render node 就会退回软件渲染，
这也是为什么早期 `mrr-gpu-check` 要专门断言"渲染器必须是 FD650，不能是 llvmpipe"。

## 8. 残影问题到底算不算解决了

分层回答，别混为一谈：

| 层面 | 状态 |
|---|---|
| 代码路径 | **已消除**：simpledrm/KMSRO 跨设备扫描不再参与出图 |
| 运行态 | **未见复发**：11-22 之后全部文档里没有新的残影报告，11-26 锁屏/美化/监视器几轮操作都在同一会话内完成，未提及拖尾 |
| 专项回归 | **没有**：仓库里不存在"拖尾已消失"的验收记录，最后一次出现"残影/拖尾"字样是 11-20 的 `arch-real-device-verification.md:650` |

所以正确的说法是：**`docs/gpu-trails-issue.md` 记录的那个缺陷，其成立前提已经不存在了**；
但"没有残影"这件事目前是**代码推断 + 无复发**，不是签字验收。

想把它变成验收结论，用这套判定：

```sh
# 1. 确认显示不再是 simpledrm
cat /sys/class/drm/card*/device/uevent | grep DRIVER    # 应为 msm
# 2. 确认渲染器是硬件
mrr-gpu-check                                          # FD650，不是 llvmpipe
# 3. 拖一个窗口横跨屏幕 10 秒，停下看边缘有无旧边框残留
# 4. 同时看内核有没有 GPU fault
dmesg | grep -iE "gpu|a6xx|iommu" | grep -i "fault\|timeout"
```

三项都干净才算闭环。第 3 步必须人眼，脚本判不了。

## 9. 证据文件

| 内容 | 路径 |
|---|---|
| 面板驱动源码 | `.scratch/panel-auo-otm1901a.c` |
| 注入脚本（含 Kconfig/Makefile/msm_drv 三处改动） | `.scratch/apply-otm1901a.sh` |
| 刷机顶层 DTS | `dts/sm8250-huawei-mrr-w29-gpu-audio-gravity-v10-radios.dts` |
| 面板节点定义 | `dts/sm8250-huawei-mrr-w29-common.dtsi:849` |
| 当前刷机包 | `out/mic4-smp2p13/`（DTB `mic4-otg10.dtb`，含 SHA256SUMS） |
| 真机面板日志 | `logs/` 内 `panel-auo-otm1901a ae94000.dsi.0: ...` 系列 |
| 唤醒后 DPMS 状态 | `logs/verify/powerdevilr-wake.txt`（`dpms=On bl=0`） |
| 亮度双芯片验证 | `docs/current-issues-20261122.md`（`74 → 37 → 74`） |
| 旧残影记录（历史，前提已失效） | `docs/gpu-trails-issue.md`、`docs/gpu-desktop-validation.md` |

## 10. 未验证 / 风险

1. **冷启动依赖 ABL 的初始化状态**。驱动不发完整 DCS init 序列，靠"ABL 已经点亮过
   这块 DDIC"这一前提。如果哪天从 EDL 冷刷、或 ABL 走了不同分支导致面板未被初始化，
   mainline 没有能力自己把它点亮。
2. **`unprepare()` 不关电是有意的技术债**。换可靠性，付功耗。s2idle 时应由
   `AllowSuspend/MemorySleepMode` 那层管，但面板本身始终带电。
3. **s2idle 唤醒后屏幕可能仍是黑的**，那是 `TurnOffDisplayIdleTimeoutWhenLockedSec`
   到点关屏，不是 resume 失败——需要 `kscreen-doctor --dpms on` 或物理输入点亮。
   已确认是预期行为（`docs/lockscreen-regression-20261126.md` 第 9.3 节）。
4. **DSI PLL 在 probe 阶段报锁失败**是已知日志噪音，真正 mode set 时按 1600×2560
   重新配置并锁上。修复方案见 `docs/apr-dsi-probe-warnings-20261126.md`，属"降噪"
   而非功能缺陷。
5. **触摸不唤醒屏幕**。GT7382 仍是 20 ms 轮询诊断模块，没有手势唤醒路径。
6. **`/sys/class/drm/cardN-DSI-1` 的 N 会变**（当前是 `card1`）。任何脚本都不要
   硬编码 card0 或 card1，用 glob 匹配 `card*-DSI-1`。

## 11. 回退

显示链路与刷机包绑定，回退单位是**整包**，不是单个文件：

```sh
# 回到上一个已验证包
scripts/flash-usb7-charge.ps1          # 或按 out/ 内对应 manifest 回刷
```

不要单独替换 DTB：panel 驱动是编进 `Image` 的，DTB 与内核必须同批。
PHY 时序、lane 数、`separate_gpu_kms` 改名三者任一单独回退都会黑屏或退回软件渲染。
