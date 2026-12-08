# v74-D / E3-0 + E3-A：IRQ 触发类型核实 与 帧发生器起帧成功率实测

- 设备：MRR-W29，v73b 内核（未刷机、未改代码、未改 DTS、未重构建）
- 时间：2026-11-17，设备 uptime 5127–5218 s
- 工具：`tools/v74d/e3a.sh`（3367 B / md5 `e5fe86d4…`）
- 原始输出：`logs/v74d-e3a.log`（两轮试运行 + 十轮正式）
- 设备侧留存：`/tmp/e3a-2.log`、`/tmp/e3a-10.log`、`/tmp/e3a.sh`
- 现场状态：`control=auto`、`runtime_status=suspended`、`write overflow` 计数 **15**（本轮全程未增加）、mixer control 仍为 1

---

## 0. 摘要与两处自我更正

### 0.1 本轮确定的事

1. **IRQ 触发类型三方一致地指向"上升沿"**：DTS 声明 `LEVEL_HIGH`，驱动 `request_irq` 传 `IRQF_TRIGGER_RISING`，`/proc/interrupts` 实测打印 `Edge`。源码链证明 `request_irq` 的显式标志**覆盖** DTS（`kernel/irq/manage.c:1717`），GIC 接受并落盘（无 `Setting trigger mode ... failed`）。**H-9 的前提成立。**
2. ~~**帧发生器起帧是概率性的**：12 次有效 resume 中 **7 次失败、5 次成功（失败率 58.3%）**。~~ **【E3-A4-S 已撤回】** 计数守恒显示那 5 次"成功"期间 FIFO 零净排空 ⇒ 应读作"5 次在 50 ms 轮询窗口内短暂看到 bit0"，**不是"起帧成功"**。见 `docs/v74d-e3a4s-source-audit.md` §2.7。
3. **每次 resume 恰好产生 1 个 TX 中断，与起帧成败无关**（12/12 都是 `dIRQ_T=+1`）。起帧成败**不由该中断携带**，`swrm_wait_for_frame_gen_enabled()` 是纯寄存器轮询。

   *补注（备份复核时发现）*：E3-A 的 `S1` 在 `echo on` 返回后**立即**采样，得 `+1`；E3-A3 把采样点放在**全寄存器 dump 之后**，同样一轮得 `+2`。两者唯一的方法差异就是"dump 是否在测量窗口内"，且 E3-A3 的 R12（dump 耗时 216 ms，其余轮 ~28 ms）得 `+5`。⇒ **多出来的那 1 个（多耗时的轮次更多）是"在 active 窗口内停留"带来的，不是 resume 带来的**。据此 `+1` 指 resume 本身，与 dump 无关；引 E3-A3 的 IRQ 增量时必须扣掉这个窗口偏移。
5. **12 次 resume + 12 次 suspend，`write overflow` 增量全为 0**。⇒ **在 FIFO 还有空位时**（当时 count 只有 1~12 < depth 16），resume 分支 B 与 suspend 路径的写都没被拒绝。*注：这不等于"suspend 不发命令"——`sdw_bus_clk_stop()` 是无条件广播，见 `docs/v74d-resume-clk-chain-audit.md`。*

### 0.2 更正我上一轮的两处表述

| 我上一轮说的 | 实际 |
|---|---|
| `BIT(19) CMD_IGNORED_AND_EXEC_CONTINUED` 证明"命令确实被执行过、只是 slave 没应答" | **过度解读。** 该位只说明"命令被忽略且执行继续"，不能推出 slave 未应答，也不能推出命令成功完成。它只证明**命令引擎在推进**，仅此而已。 |
| `/proc/interrupts` 的 12 次 = 硬件产生 12 次中断 | **不等价。** 它只统计 handler 被调用次数；挂起期间的同类型边沿会被 GIC 合并，硬件事件数 ≥ handler 次数。 |

### 0.3 ~~更正 H-2'~~ **【本节结论已于同日撤回，见 §0.4】**

> 本节原文根据"12 次 autosuspend，`write overflow` 增量 0/12"推断"suspend 路径不发命令"。
> **该推断是错的**，已在同日补充的源码审计（`docs/v74d-resume-clk-chain-audit.md` §5）中撤回。
> 保留原文以留痕，但请勿引用本节结论。

### 0.4 撤回 §0.3，并更正对"0 次 overflow"的解读

源码显示 `swrm_runtime_suspend()`（`qcom.c:1775-1790`）**每次都会**执行：

```
sdw_bus_prep_clk_stop() → sdw_bus_clk_stop()
    └─ sdw_bwrite_no_pm(BROADCAST, SDW_SCP_CTRL, CLK_STP_NOW)   bus.c:1162
```

**每轮 suspend 确实发一条广播命令。** 之所以 12 轮都没有 `write overflow`：

`swrm_wait_for_wr_fifo_avail()`（`qcom.c:455-479`）检查的是**"有没有空位"**，不是"能不能排空"——FIFO 空时首读 `count=0` 立即返回 true；深度为 **16**（E2 实测），要连塞 16 条才报错；12 轮只有 ≤12 条残留。

⇒ **0 次 overflow 与"帧发生器一直没起来、命令一直淤在 FIFO"完全兼容。** 真值需要读一次 `0x30C`，见 `docs/v74d-resume-clk-chain-audit.md` §5.3。

至于 **0 次 IRQ**，原因不是"没发命令"，而是**广播没有应答**：`sdw_bus_prep_clk_stop()` 跳过 `status != ATTACHED` 的 slave（`bus.c:1073-1075`），未挂接的 slave 对广播"ignore"；`wait_for_completion_timeout(&ctrl->broadcast, 100 ms)`（`qcom.c:516`）超时 → `SDW_CMD_IGNORED` → `-ENODATA` → 被 `bus.c:1165` 与 `qcom.c:1785` 两处白名单吞掉。这条 100 ms 与实测"S2 → suspended ≈ 3.1 s（延迟 3000 ms + 约 100 ms）"吻合。

`4436.345` 那条 overflow 因此**回到 H-2 的原始归因**（suspend 广播），只是它需要"FIFO 已被失败 PCM 尝试塞满"这个前提。

---

## 1. E3-0：IRQ 触发类型核实（只读）

### 1.1 三方对照

| 环节 | 值 | 出处 |
|---|---|---|
| DTS 声明 | `interrupts = <GIC_SPI 297 IRQ_TYPE_LEVEL_HIGH>`（swr2）/ `<GIC_SPI 298 …LEVEL_HIGH>`（swr1） | `arch/arm64/boot/dts/qcom/sm8250.dtsi:2770`、`:2724` |
| 驱动请求 | `IRQF_TRIGGER_RISING \| IRQF_ONESHOT` | `drivers/soundwire/qcom.c:1627-1631` |
| **实际生效** | **Edge（上升沿）** | `/proc/interrupts`：`164 … 330 Edge soundwire` / `165 … 329 Edge soundwire` |

### 1.2 为什么"实际生效"这一栏可信

不是从 DTS 或驱动参数推断，而是读内核**已落盘**的 IRQ 描述符：

1. `__setup_irq()`（`kernel/irq/manage.c:1717-1723`）：`if (new->flags & IRQF_TRIGGER_MASK) ret = __irq_set_trigger(desc, new->flags & IRQF_TRIGGER_MASK);`
   → 驱动给了显式触发标志，就**一定**调用 `__irq_set_trigger()`。DTS 的 level 设置到这一步已被覆盖。
2. `__irq_set_trigger()`（`kernel/irq/manage.c:925-977`）：`chip->irq_set_type()`（GIC 实现）→ 成功则 `irqd_clear(IRQD_TRIGGER_MASK)` + `irqd_set(flags)` + 清/置 `IRQD_LEVEL`。
3. `/proc/interrupts` 的 `Edge` 字样（`kernel/irq/proc.c:594`）打印的是 `irqd_is_level_type(&desc->irq_data) ? "Level" : "Edge"`，**读的就是第 2 步落盘的 `IRQD_LEVEL` 位**。

⇒ 三处独立源码点 + 一处运行时输出，全部指向"最终就是上升沿"。且 `dmesg | grep -c "Setting trigger mode"` = **0**，说明 GIC 的 `irq_set_type` 没有拒绝。

### 1.3 你要求确认的另两项

| 项目 | 结果 |
|---|---|
| `/proc/irq/N/type`、`/proc/irq/N/trigger` | **不存在**。该内核未开 `CONFIG_GENERIC_IRQ_DEBUGFS`（`/sys/kernel/debug/irq/irqs/` 也不存在） |
| 替代证据 | `/proc/irq/N/spurious`：两个 IRQ 均 `count 0 / unhandled 0 / last_unhandled 0 ms` ⇒ 每次交付都被 handler 认领，无伪中断 |
| 唤醒中断是否也在生效 | **不在**。DTS 只有 1 个 interrupt spec，`of_irq_get(of_node, 1)` 取不到 → `wake_irq ≤ 0` → 那段 `IRQF_TRIGGER_HIGH` 分支从未执行（`/proc/interrupts` 无 `swr_wake_irq` 条目） |
| 中断归属 | IRQ 164 = hwirq 330 = SPI 298 = **3210000（RX master）**；IRQ 165 = hwirq 329 = SPI 297 = **3230000（TX master）** |

### 1.4 结论的边界

H-9 现在有了"触发类型确实是边沿"这个硬前提，但**触发类型错配本身不是故障的充分条件**：`spurious=0` 说明边沿没有被误判、没有被丢弃成伪中断。边沿模式只在"状态位已置起、线路已为高、handler 又不再被调用"时才会变成丢中断。上一轮观察到的 `0x200=0x80080020` 挂了 280 s，正是这个几何关系，但**本轮没有新证据证明它在故障时刻真的发生**。

---

## 2. E3-A：实验协议与实际有效性

按你的修正版执行，四个采样点全部落到脚本里：

| 点 | 动作 | 记录 |
|---|---|---|
| S0 | `control=auto` 且轮询等到 `suspended` | status、IRQ 164/165、ovf、lnk、dsy、dmesg 行号 |
| S1 | `echo on`（同步触发 resume） | 同上 + S0→S1 新 dmesg 全文 |
| S2 | `echo auto`（此时仍 active） | status、IRQ、ovf |
| S3 | `sleep 4` + 轮询等到 `suspended` | 同上 + S1→S3 新 dmesg 全文 |

**有效性判据**（S0=suspended ∧ S1=active ∧ S3=suspended）全部满足：**12/12 VALID**。这条判据是本轮最重要的设计修正——它排除了"`echo auto` 之后其实没挂起、下一轮 `echo on` 只是空转"这种伪样本。

`trap restore EXIT INT TERM` 保证异常退出也把 `control` 还原为 `auto`；实测结束时 `FINAL ctl=auto st=suspended`。

---

## 3. 结果

### 3.1 逐轮台账（按时间顺序，含两轮试运行）

| # | resume 起帧 | TX IRQ 增量 | ovf 增量 | suspend 期 IRQ | 失败日志时刻（相对 S0） |
|---|---|---|---|---|---|
| P1 | **失败** | +1 | 0 | 0 | +69 ms |
| P2 | 成功 | +1 | 0 | 0 | — |
| R1 | 成功 | +1 | 0 | 0 | — |
| R2 | 成功 | +1 | 0 | 0 | — |
| R3 | **失败** | +1 | 0 | 0 | +72 ms |
| R4 | **失败** | +1 | 0 | 0 | +69 ms |
| R5 | **失败** | +1 | 0 | 0 | +67 ms |
| R6 | **失败** | +1 | 0 | 0 | +65 ms |
| R7 | **失败** | +1 | 0 | 0 | +72 ms |
| R8 | **失败** | +1 | 0 | 0 | +68 ms |
| R9 | 成功 | +1 | 0 | 0 | — |
| R10 | 成功 | +1 | 0 | 0 | — |

- **失败率 7/12 = 58.3%**（95% 置信区间约 28%–85%，样本仍偏小）
- TX IRQ：12 次 resume 全部 **+1**；12 次 suspend 全部 **+0**
- RX IRQ（164）：全程 **11，零增量**，12 轮里一次都没被唤醒
- `write overflow`：全程 **15，零增量**

### 3.2 关于"6 连败"的聚类，我不认为它有意义

序列是 `F O O O F F F F F F O O`，中间有 6 连败，看起来像"状态相关"。但算一下：12 次公平抛硬币出现至少一次 ≥6 连的概率约 **56%**。所以这个聚类**完全不足以拒绝独立同分布**。不要据此引入"某种状态在累积"的新假设——那是上一轮 H-3"棘轮"的翻版。

### 3.3 帧发生器启动时序的结构性事实（源码，非观测）

上一轮我说分支 B 的 `usleep_range(100,105)` 太短。**这个表述不够准**，真正的问题更硬：

```
qcom.c:1714   clk_prepare_enable(ctrl->hclk);        ← macro MCLK 此刻才开始准备
qcom.c:1733   reset_control_reset(ctrl->audio_cgcr);
qcom.c:1744   reg_write(SWRM_MCP_BUS_CTRL, SWRM_MCP_BUS_CLK_START);   ← 之间没有任何延时
```

三点叠加：

1. 分支 B 里 `clk_prepare_enable` 与 `BUS_CLK_START` 写入之间**零延时**（分支 A 至少还有 `usleep_range(100,105)` + 一次完整 `qcom_swrm_init`）。
2. `SWRM_MCP_BUS_CLK_START` 是 **BIT(1) 自清脉冲**：E2 实测 `0x1044` 读回 `0`，写进去就被硬件消费掉了。
3. 此后 `swrm_wait_for_frame_gen_enabled()` 的 100×500 µs（≈50 ms）是**纯轮询读取**，它只能"等"，**不能补发**那个脉冲。

⇒ **脉冲若在 MCLK 稳定前被消费，就永久丢失；后面等 50 ms 还是 5 s 都没用。** 这解释了为什么失败轮的日志时刻稳定落在 S0+65~72 ms（≈串口回显 + 4 次寄存器写 + 满 50 ms 轮询），也解释了为什么失败是概率性的——它取决于 MCLK 那一瞬间是否已稳。

---

## 4. 因果模型（当前版本）

```
resume (branch B, clock_stop_not_supported=false)
  ├─ clk_prepare_enable(hclk=txmacro mclk)          [无延时]
  ├─ reset_control_reset(audio_cgcr)
  ├─ write MCP_BUS_CTRL = BIT(1)  ← 自清脉冲，58% 概率被吞
  ├─ write INTERRUPT_CLEAR / MASK / CPU_EN
  ├─ poll 0x014 BIT(0) ×100 (≈50ms)  ← 只能等，不能补发
  └─ 失败仅 dev_err("link failed to connect")，函数恒 return 0   ← 错误被完全吞掉

若帧发生器未起：
  链路无帧 → 命令无法传输 → 后续任何“发命令”的动作都会把 cmd FIFO 推向 count==depth
  → swrm_wait_for_wr_fifo_avail() 返回 false
  → qcom_swrm_cmd_fifo_wr_cmd() return SDW_CMD_FAIL_OTHER
  → find_response_code(): default → **-EIO**（不是 -EINVAL）
```

**关键判据：overflow 与 `hw_params=-22` 不是同一个错误码。** 这一条把原本很诱人的"一条根因解释全部现象"堵死了：

- `SDW_CMD_FAIL_OTHER` → `find_response_code()`（`bus.c:217-232`）落到 `default:` → **-EIO**
- `-22`(-EINVAL) 只出现在 `bus.c` 的地址分页校验（`:376/:388/:393/:399`，每处都有 `pr_err`，日志里一条都没有）和 stream 参数校验（`:1297-1350`）
- FE 侧 `q6asm_dai_hw_params()`（`q6asm-dai.c:495-515`）无条件 `return 0`

⇒ **修好帧发生器，`write overflow` 会消失，但 `hw_params` 未必变 0。** 这一点必须先说清楚，否则修复后会出现"故障没修好"的误判。

---

## 5. 假设状态更新

| 假设 | 上一轮 | 现在 | 依据 |
|---|---|---|---|
| **H-8** resume 起帧时序（自清脉冲在 MCLK 稳定前被消费） | 新提，中高 | **成立（强）** | 58.3% 概率性失败；12 次 resume 中成败与任何计数无关；源码确认零延时 + 自清 + 只能等不能补发 |
| **H-9** 边沿触发丢中断 | 中高 | **前提成立，因果未定** | 三方确认 Edge；`spurious=0`；但本轮每次 resume 都有 1 次 handler 调用，边沿机制在本场景下**工作正常** |
| H-1 resume 分支 B 恢复不完整 | 高 | **保留（已确认为真但非直接病因）** | 配置寄存器全部保留（E2 已证），真实缺陷是"分支 B 不重跑 `qcom_swrm_init`、不重发启动脉冲、且吞掉失败返回值" |
| H-2' 报错来自 suspend 广播 | 已证实 | **撤回** | 12 次干净 suspend：`write overflow` 增量 0/12、TX IRQ 增量 0/12 |
| H-3 FIFO 锁死不可自愈 | 否（已撤） | 仍否 | 同 E2 |
| H-4 / H-5 / H-6 / H-7 | 已否/排除 | 不变 | — |

### H-9 待回答的子问题

本轮 12 次 resume 每次都有 1 个 TX 中断，且都在**起帧判定之前或同时**发生。这个"每次恰好 1 个"的确定性很高（12/12），不像随机事件。它可能来自 resume 里 `MASTER_CLASH_DET` 相关的固定动作。要不要追这个中断是谁、在何时产生，取决于后面是否还需要解释 broadcast 完成超时——如果帧发生器修好后 broadcast 就不再超时，这个问题会自然消失，不必单独投入。

---

## 6. 未解决的问题

1. **失败率是否随"挂起时长"变化**。本轮所有轮次的挂起时长都约 4.2 s，**没有任何变异**，因此无法区分"每次都是固定概率的 MCLK 竞争"与"挂起越久越容易失败（PLL/电源完全掉电）"。这是 H-8 内部的两个分支，直接影响修法（加延时 vs 每次重跑 init）。
2. **帧发生器失败后会不会自己起来**。E2 读到 `0x014=0x01`（某一时刻是开的），但那次是另一次 resume。本轮无寄存器采样，不能判定"失败是永久丢失还是延迟到来"。
3. **`-22` 的精确归属**（原 E4）。已知不是 FIFO 路径（-EIO），也不是 FE hw_params（恒 0）。候选在 DPCM BE 的 `q6afe_dai_hw_params` 或 stream 参数校验。**这一条与 SoundWire 修复正交**。
4. **RX master（3210000）12 轮零唤醒**。它不在本卡任何 DAI Link 里（卡 debugfs 只有 3 条 FE），所以不会被 TX 的 resume 带起来。之前 7/7 失败来自另一条触发路径（原 E3）。

---

## 7. 建议的下一步

### E3-A2（推荐，纯 sysfs，可回退，不改代码）

只加一个自变量：**挂起时长**。用同一条脚本，把 `autosuspend_delay_ms` 设为两个极端值各跑 8~10 轮，比较失败率：

```sh
D=/sys/devices/platform/soc@0/3230000.soundwire
echo 200  > $D/power/autosuspend_delay_ms   # 冷启概率低
./e3a.sh 10
echo 8000 > $D/power/autosuspend_delay_ms   # 冷启概率高
./e3a.sh 10
echo 3000 > $D/power/autosuspend_delay_ms   # 复原
```

判据：
- 失败率随挂起时长显著上升 → **电源/PLL 完全掉电 → 启动脉冲必须重发**，修法方向是"失败后补发"而非"加长延时"；
- 失败率与挂起时长无关 → 纯 MCLK 相位竞争，修法方向是"等 MCLK 稳定再发脉冲"。

两种修法完全不同，但都不需要预先改代码。

### E3-B（需单独授权构建）

只有在 E3-A2 仍分不开、或需要用 `0x1044` / `0x014` 的**逐次读数**直接观测时才做。届时最小改动是：在 `qcom.c:1744` 前后各记一次 `0x1044` 与 `0x014`，并在 `swrm_wait_for_frame_gen_enabled` 失败时把 `ctrl->version` / `wr_fifo_depth` / `0x30C` 一并打印。**一次只加日志，不改时序、不改返回值。**

### 按你说的，暂不做

不改 `IRQF_TRIGGER_RISING`；不加长 `usleep_range`；不在 resume 里补 `qcom_swrm_init()`；不同时修 H-8 与 H-9。串口拉取脚本按你的指示延后处理（本轮日志同样用控制台 transcript 落盘，设备端 `/tmp/e3a-10.log` 保留）。
