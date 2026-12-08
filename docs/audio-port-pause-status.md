# Linux 音频移植：阶段性暂停记录

日期 2026-11-17 · 决定：**暂停**（不是整条路线失败）

---

## 一、已经做成的事

按依赖顺序，每一层都是实打实跑通并验证过的：

| # | 成果 | 判据 |
|---|---|---|
| 1 | QRTR / PDR 通路打通 | `Adding APR/GPR dev` 出现、PDR lookup 生效（0017） |
| 2 | q6afe 时钟投票修复 | `AFE failed to vote` 从 20+ 条降为 0（0015） |
| 3 | SoundWire 主控驱动绑定 | `3230000.soundwire` / `3210000.soundwire` 双控制器 probe 成功 |
| 4 | WCD938x 双端点枚举 | 枚举完成，Slave 状态可读 |
| 5 | ALSA 声卡注册 | `/proc/asound/cards` 出现 `Huawei MatePad Pro 10.8 2021 (MRR-W29)` |
| 6 | Machine Driver 加载 | `mrr-kona.c` probe 到底，四槽 TDM 6144000 Hz |
| 7 | Capture DPCM 路由建立 | WCD Capture 的 DAI 链 `wcd938x-sdw-tx → SDW Pin0 → tx_macro_tx1` |

这是一段完整的底层驱动移植工作：从总线枚举到声卡实例化，全链路是通的。

## 二、唯一卡住的地方

**SoundWire runtime resume 之后的稳定起帧。**

- 症状：`swrm_wait_for_frame_gen_enabled` 超时 → `link status not disconnected` → `link failed to connect`
- 概率：12 次真实 resume 中 7 成 5 败（58%），同一次启动内交替出现
- 影响范围：只要不复位控制器就不会自愈；FIFO 计数是棘轮，`FLUSH` 三个入口在正常运行路径上均不可达

## 三、已排除的解释（按证据强度）

| 假设 | 结论 | 依据 |
|---|---|---|
| 驻留时间（5 s vs 300 s） | 排除 | A2：两组各 2 成 1 败，完全对称 |
| 脉冲前 +1 ms 延时 | 排除 | v74f：C1 成、3.72 s 后 C2 败，签名不变 |
| FIFO 满导致起帧失败 | 排除 | 冷启动首次 resume 时 FIFO 近乎全空仍失败 |
| 寄存器配置丢失 | 排除 | E2 全量 dump 与健康态仅 6 处差异，配置位完好 |
| IRQ 触发类型配置错 | 排除 | 三方核实：DTS 写 LEVEL_HIGH，驱动传 RISING，内核实际按 Edge 装 |
| `0x014.bit0 = 1` 等于帧在发 | 否定 | 计数守恒 0+1+12=13，5 次"轮询通过"期间 FIFO 零净排空 |
| 分支 B 少做 init 的 13 步 | 降级 | 58% 成功率下不可能是充分原因，最多是提高概率的因素 |

## 四、仍然开着的假设（未验证，不要当结论）

1. **`COMP_CFG.ENABLE` 的前置状态**：init 在 `ENABLE=0` 时发 `CLK_START`，分支 B 在 `ENABLE=1` 之后发。
   这是两条路径唯一"动作相同、前置状态不同"的点。**无证据证明是根因**，且验证方式若涉及直接
   改写寄存器，风险高于加睡眠，不建议轻率尝试。
2. **更长时间尺度或其它插入点**：10–100 ms、脉冲之后、`clk_prepare` 与 `clk_enable` 之间，均未被覆盖。
3. **硬件/固件侧前置条件**：SWR 帧发生器可能需要 slave 侧或 ADSP 侧某个动作，纯 CPU 侧路径无法满足。

## 五、为什么停在这里

不是因为投入不够，而是因为**当前证据链已经无法再往前走**：
所有可从 sysfs / dmesg / 只读寄存器得到的信号都已采集并交叉验证过，剩下的分支要么需要改硬件寄存器，
要么需要厂商资料。继续加大实验次数只会重复同一个 58%。

重开条件（任一满足即可）：

- 拿到 SWR 帧发生器的寄存器手册，能解释 `0x014` 的 bit3 与 `0x370`
- 拿到同平台（SM8250 + WCD938x）可对照的厂商或主线实现
- 出现能直接观测 SWR 链路物理层状态的工具（示波器/逻辑分析仪抓 SWR 时钟与数据线）

## 六、当前现场

| 项 | 状态 |
|---|---|
| 源码树 | 已回滚，`qcom.c` md5 `49876c1e…`，`git diff` 为空 |
| 设备 | **已刷回 v73b 基线**（`#35 SMP PREEMPT Mon Nov 16 23:00:16`），声卡在位，`auto / suspended / 3000`，lf=0 ov=0 HELLO=0 |
| v74f 镜像 | 不再在设备上；产物仍在 `out/dualboot-mrr-w29-v74f/`，需要复现时同样用 fastboot 写回 |
| 补丁与产物 | 全部保留：`patches/diag/0018-…`、`out/candidate-v74f-hclk-settle/`、`out/dualboot-mrr-w29-v74f/` |

## 七、证据索引

| 文档 | 内容 |
|---|---|
| `docs/v74c-swrm-fifo-audit.md` | FIFO 写路径与 FLUSH 入口审计 |
| `docs/v74c-e1v5-runtime-pm-isolation.md` | runtime PM 隔离实验 |
| `docs/v74c-e2-register-read.md` | 全量寄存器 dump 与差分 |
| `docs/v74d-e3a-frame-gen-irq.md` | 帧发生器与 IRQ 触发类型三方核实 |
| `docs/v74d-resume-clk-chain-audit.md` | resume → MCLK 调用链 |
| `docs/v74d-e3a3-fifo-active-sample.md` | active 窗口 FIFO 采样（8 次溢出与满计数一一对应） |
| `docs/v74d-e3a4s-source-audit.md` | `0x014` / `0x370` 写入点全树审计 |
| `docs/v74e-cold-boot-first-resume.md` | 冷启动首快照 |
| `docs/v74e-e3a2-dwell-alternation.md` | 驻留时间交替实验（8 轮） |
| `docs/v74f-preflash-audit.md` | T-1 刷机前审计 |
| `docs/v74f-t1-result.md` | T-1 验收结果（否证） |
| `logs/v74f-t1-dmesg.log` | 最后一次失败现场的完整 dmesg（668 行） |
