# v74-D / E3-A4-S：`0x014` 写入路径、CMD FIFO 写入与消费、`0x370` 位定义

**性质**：只读源码审计。未修改任何一行代码，未触碰设备。
**基线**：`/h/matepad-linux/linux`，`drivers/soundwire/qcom.c` 1838 行，md5 `49876c1e13926de8cd3b7c45655765c4`（与 v74-C 审计一致，本轮未变）。
**日期**：2026-11-17

---

## 0. 摘要

| 编号 | 结论 | 强度 | 依据 |
|---|---|---|---|
| **A-1** | 本内核**没有任何一行 CPU 驱动代码写 `0x014`**。`SWRM_COMP_STATUS` 只有 2 处引用：宏定义和布局表；只有 1 处运行时访问，且是 `reg_read` | **确定（限 Linux CPU 路径）** | §2.2 全树 grep；§2.3 六条间接路径逐一排除 |
| **A-2** | 因此在 active 窗口内，`0x014.bit0` 由 1 变 0 **不能归因于本驱动的写操作**；该寄存器**不经过 regmap 缓存**（本板 `ctrl->regmap` 为 NULL，`reg_write` 与硬件 1:1）。其变化应进一步从**硬件状态机、ADSP/LPASS 固件等其它系统级访问主体**解释 | **高** | §2.4 §2.5 |
| **A-3** | 上一轮列为候选的 **P2（resume 返回后时钟被提前释放）被结构性排除**。剩余：P1（bit0 是瞬态）/ P3（`0x014` 是状态编码）/ P4（ADSP 等外部 EE 干预） | **高** | §2.6 |
| **A-4** | **E3-A 的「5/12 起帧成功」必须撤回。** E3-A 的 5 次轮询通过期间，FIFO **零净排空**（计数守恒 13 = 1 + 12）。⇒ `0x014.bit0 = 1` 不代表帧在运行。但**不能**据此断言"帧从未产生过有效帧"——见 §2.7 的三种替代解释 | **中高（区分力止于"非有效净排空"）** | §2.7 |
| **B-1** | 写入 WR CMD FIFO 的软件入口只有 2 个寄存器写点：`0x300`（写命令）与 `0x304`（读命令，同计入一个 count 字段）。除此之外全系统无第三个写点 | **确定** | §3.1 |
| **B-2** | 每个 autosuspend 周期**应 +1 条**，代码侧：`prep_clk_stop` 对本板 codec 产生 0 条命令、`clk_stop` 产生 1 条广播（无条件执行）、`exit_clk_stop` 产生 0 条。**实测 12 轮为 12 次 +1，但有 1 格（`r0→r1`）净增为 0**，故为高概率而非严格恒等 | **高（有一格反例）** | §3.3、§2.7 末 |
| **B-3** | count 的减少**依赖"帧在跑"，不依赖"时钟在"**：`control=on` 期间 SWR 时钟（`SWR_CLK_EN=1`）确实在，但 9 轮里 count 只掉过 1 | **高** | §3.4 |
| **B-4** | FLUSH 有 **3 个**入口，不是 1 个（上一轮我说"唯一在中断里"是错的）：`qcom.c:791`、`:800`、`:562`。但写路径的拒绝发生在写寄存器之前，永不产生 `BIT(6)` ⇒ `:791` 对本故障不可达 | **确定** | §3.5 |
| **B-5** | **新发现两处不对称**：① `qcom.c:541` 读命令**忽略** FIFO 可用性检查的返回值，满了照写；② `qcom.c:992-998` 把 `SDW_CMD_FAIL_OTHER` 改写成 `SDW_CMD_IGNORED`，丢掉失败原因 | **确定** | §3.6 |
| **B-6** | `BIT(19) CMD_IGNORED_AND_EXEC_CONTINUED` 的处理分支是**死代码**（循环只到 16，`intr_mask` 也只到 16）。它一直挂着，直到某次 `BIT(5)` 事件让全量清除顺带清掉它 | **确定** | §3.8 |
| **C-1** | `0x370` 在整个内核树里**没有任何符号定义，也没有任何写入点**。它不是 `0x1C` 步长那组状态寄存器的成员 | **确定** | §4.1 §4.2 |
| **C-2** | `0x00 → 0x10` 的两个样本同时符合"WR FIFO 峰值占用"和"粘滞满标志"两种解释，**无法从源码判定**，需要一次判别性读数 | **中** | §4.3 §4.4 |

---

## 1. 基线与方法

### 1.1 本板走的是哪条读写路径（这决定了后面所有推理）

`qcom.c:1548-1566`：

```c
#if IS_REACHABLE(CONFIG_SLIMBUS)
	if (dev->parent->bus == &slimbus_bus) {
#else
	if (false) {
#endif
		ctrl->reg_read  = qcom_swrm_ahb_reg_read;      /* 经 regmap + AHB 桥 */
		ctrl->reg_write = qcom_swrm_ahb_reg_write;
		ctrl->regmap    = dev_get_regmap(dev->parent, NULL);
	} else {
		ctrl->reg_read  = qcom_swrm_cpu_reg_read;      /* ← 本板 */
		ctrl->reg_write = qcom_swrm_cpu_reg_write;
		ctrl->mmio      = devm_platform_ioremap_resource(pdev, 0);
	}
```

本板 `3230000.soundwire` 是 platform device（父设备不是 slimbus），所以：

- `reg_read` = `readl(ctrl->mmio + reg)`（`:374`）
- `reg_write` = `writel(val, ctrl->mmio + reg)`（`:381`）
- **`ctrl->regmap` 为 NULL**，没有 regmap 缓存、没有影子寄存器、没有批量回放。

由此得到一条对后面很关键的性质：**在这个驱动里，`reg_write` 与硬件写入是 1:1 的，不存在"写进 cache 没落硬件"这种情况。** 所以"某个寄存器值没变"可以直接读成"没有人写过它"。

### 1.2 审计范围

| 任务 | 范围 | 手段 |
|---|---|---|
| A | `0x014` 全部写入点，含间接写入与异步关停 | 全树 grep + 逐函数读 |
| B | WR CMD FIFO 的写入者、消费条件、FLUSH 入口 | `qcom.c` 全文 + `bus.c` 时钟停止三函数 |
| C | `0x370` 定义 | 全树 grep + 地址算术 |

---

## 2. 任务 A：`0x014` 的全部写入点

### 2.1 寄存器身份

```c
qcom.c:26   #define SWRM_COMP_STATUS          0x014
qcom.c:29   #define SWRM_FRM_GEN_ENABLED      BIT(0)
qcom.c:236  [SWRM_REG_FRAME_GEN_ENABLED] = SWRM_COMP_STATUS,   /* swrm_v1_3_reg_layout */
```

`swrm_v1_5_data`（本板，HW version `0x01050001`）复用 `swrm_v1_3_reg_layout`，所以 `SWRM_REG_FRAME_GEN_ENABLED` 就是 `0x014`。这一点 v74-D 已核过，本轮复核一致。

### 2.2 全树访问点

`grep -rn "SWRM_COMP_STATUS"` 在整个 `linux/` 下只有两行：宏定义（`:26`）和布局表（`:236`）。

运行时代码里，对该地址的访问只有一处：

```c
qcom.c:860-878   static bool swrm_wait_for_frame_gen_enabled(struct qcom_swrm_ctrl *ctrl)
	qcom.c:866       ctrl->reg_read(ctrl, ctrl->reg_layout[SWRM_REG_FRAME_GEN_ENABLED], &comp_sts);
	qcom.c:868       if (comp_sts & SWRM_FRM_GEN_ENABLED) return true;
```

调用它的只有三处，全部是**轮询**，没有一处写：

| 调用点 | 场景 | 返回值是否被用 |
|---|---|---|
| `:949` | `qcom_swrm_init()` 末尾 | **被丢弃** |
| `:1724` | resume 分支 A（`clock_stop_not_supported`） | 用了，失败打 `link failed to connect` |
| `:1758` | resume 分支 B（**本板**） | 用了，失败打 `link failed to connect` |

**结论 A-1：Linux CPU 驱动既不清、也不置 `0x014` 的 bit0。它只读。**

> 边界：本结论的取证范围是 **Linux 内核树**。ADSP、LPASS 固件、其它执行环境或硬件状态机是否访问该寄存器，不能因为源码 grep 不到而排除。因此下文一律表述为"本驱动未写入"，而不是"没人写过"。

### 2.3 六条"间接写入"路径逐一排除

任务要求不能只找直接写 `0x014` 的代码，要看符号化写入、批量恢复、宏驱动。逐条查：

| # | 可能的间接写入 | 是否可达本板 | 依据 |
|---|---|---|---|
| 1 | `qcom_swrm_ahb_reg_write()`（经 AHB 桥，可以写任意地址） | **不可达** | 只有 slimbus 父设备才走这条路（`:1548`）；本板走 CPU MMIO |
| 2 | regmap 缓存回放（`regcache_sync` 把旧值写回） | **不可达** | `ctrl->regmap` 为 NULL（§1.1），qcom.c 里没有任何 `regcache_*` 调用 |
| 3 | DPn 端口寄存器偏移算错、撞到 `0x014` | **不可达** | 布局表里 DPn 偏移最小是 `0x1124`（`:248`），全部 ≥ `0x1000` |
| 4 | 枚举 / SCP 写入（`SWRM_ENUMERATOR_*`） | **不可达** | 枚举寄存器 ≥ `0x500`（`:88`）；且驱动对枚举只读（`:654` `:657`） |
| 5 | 中断清除误写 | **不可达** | `INTERRUPT_CLEAR` = `0x208`（`:61`），与 `0x014` 不同址 |
| 6 | `SWRM_COMP_SW_RESET`（`0x008`，整块软复位） | **不可达（本板）** | 只在 `qcom_swrm_init()` 的调用者 —— probe 和 resume 分支 A —— 里出现（`:1718`）。本板走分支 B（`:1732`），从不写 `0x008` |

补一条容易漏的：`reset_control_reset(ctrl->audio_cgcr)` 在 resume 分支 B 里**每次都执行**（`:1733`），如果 `audio_cgcr` 存在，它会把整个音频 CSR 复位掉。本板不成立：`devm_reset_control_get_optional_exclusive(dev, "swr_audio_cgcr")`（`:1568`）在 DTS 无 `resets` 属性时返回 NULL，而 `reset_control_reset(NULL)` 是 `return 0`（`drivers/reset/core.c:376-377`）。**这一点必须记下来：它现在只是恰好安全，不是设计上安全。**

### 2.4 软件能让"帧发生器停"的全部路径

既然 bit0 只能被硬件清，那"硬件为什么会清"就等价于"SWR 时钟/复位有没有被关"。驱动里能让 SWR 时钟停的手段只有一种：

```
clk_disable_unprepare(ctrl->hclk)
   └ clk_core_unprepare → ops->unprepare = swclk_gate_disable   (lpass-tx-macro.c:2166)
        ├ regmap_update_bits(SWR_CONTROL, SWR_CLK_EN, 0)         (lpass-tx-macro.c:2171)
        ├ tx_macro_mclk_enable(tx, false)
        └ clk_disable_unprepare(tx->mclk)                        (lpass-tx-macro.c:2174)
```

`clk_disable_unprepare(ctrl->hclk)` 在 `qcom.c` 里一共 **4 处**，穷举如下：

| 行号 | 所在函数 | 触发条件 | active 窗口内是否可达 |
|---|---|---|---|
| `:856` | `qcom_swrm_irq_handler()` | 每次中断处理结束 | **可达，但成对**：`:723` 同函数内先 `clk_prepare_enable`，见 §2.5 |
| `:1691` | `qcom_swrm_probe()` 错误路径 | probe 失败 | 不可达（已 probe 成功） |
| `:1701` | `qcom_swrm_remove()` | 驱动卸载 | 不可达 |
| `:1798` | `swrm_runtime_suspend()` | runtime suspend | 不可达（`control=on` 期间 `rpm_idle` 返回 `-EAGAIN`） |

对应的"开"只有两处：`:1591`（probe）、`:1714`（runtime resume），外加 `:723`（中断线程）。

### 2.5 并发能不能把 prepare 计数打到 0

这里是本轮唯一需要论证而不是查表的地方。中断是 **threaded IRQ**（`:1627` `devm_request_threaded_irq(..., NULL, qcom_swrm_irq_handler, IRQF_TRIGGER_RISING | IRQF_ONESHOT, ...)`），跑在独立内核线程上，可以与 runtime resume 并发。所以必须排除"中断线程的 `clk_disable_unprepare` 恰好在 resume 持有引用期间把计数减到 0"。

结论是**不可能**，理由是 clk 框架的计数是串行化的：

- `clk_prepare()` / `clk_unprepare()` 全程持有该时钟的 `prepare_lock`（`drivers/clk/clk.c`），计数增减是原子段内的操作，不存在"读到 1、两个线程各自减成 0"的窗口。
- resume 在 `:1714` 拿到引用后，整个 active 期间不再释放（释放点在 `:1798`，属 suspend 路径）。
- 中断线程是"先 `:723` 加、后 `:856` 减"，同一函数内顺序执行，净变化恒为 0。

所以在 active 期间 `prepare_count ≥ 1` 恒成立，`SWR_CLK_EN` 恒为 1 —— 这也与实测吻合：E3-A3 期间 `control=on`、前后都是 `active`，`0x30C` 停在 16 且 `0x014` 恒为 `0x08`，即"时钟在、帧不在"。

### 2.6 结论 A-2 / A-3

- **A-2（高）**：`0x014.bit0` 由 1 变 0 **不能由本驱动解释**；该寄存器不经 regmap 缓存，读回值即硬件值。至于是硬件状态机自行变化、还是 ADSP/LPASS 等外部执行体写入，本报告不区分——两者都落在"Linux CPU 驱动之外"。
- **A-3（高）**：上一轮的 **P2「resume 返回后有执行体把时钟关掉」被结构性排除**。剩下三个候选：

| 候选 | 内容 | 现在的看法 |
|---|---|---|
| **P1** | bit0 是瞬态：脉冲被接受的那一瞬间置位，随后硬件自行清除；帧其实没在持续运行 | **与 A-4 相容，最可能** |
| **P3** | `0x014[3:0]` 是状态编码（`0x1`=running、`0x8`=halted），驱动只测 bit0 恰好能区分 | 仍可能，与 P1 不互斥 |
| **P4** | 外部 EE（ADSP / LPASS 固件）干预了 SWR 时钟或控制器状态 | 无法从 Linux 侧证伪，只能列为残余 |

### 2.7 计数守恒：能证明什么、不能证明什么

前提：WR CMD FIFO 的 count **没有除 §3.1 两个写点外的任何加减源**（§3.1 已穷举）。在这前提下做计数守恒：

```
E2 dump 结束       0x30C = 0x00  (count 0)          ← 实测
  └ echo auto → 1 次 autosuspend → +1（1 条 CLK_STP_NOW 广播）
E3-0               只读 /proc，零 RPM 周期           → +0
E3-A               12 轮，每轮 1 次 autosuspend      → +12
────────────────────────────────────────────────────
预期 E3-A3 R1 dump  count = 13
实测 E3-A3 R1 dump  count = 13                       ← 吻合
```

**中间那 5 次"轮询通过"没有造成任何净排空。** 如果帧发生器在那 5 次里真正持续运行，一次 resume 就足以把 13 条命令在几毫秒内发完（一帧 ≈ 800 bit @ 9.6 MHz ≈ 83 µs），count 会掉回接近 0。它没有。

#### 但是这条守恒只能支撑三件事中的前两件

| 命题 | 本证据的支撑强度 |
|---|---|
| ① FIFO 没有出现**预期的净排空** | **强支持** |
| ② 50 ms 轮询看到 `bit0=1` ≠ 帧正常运行 | **强支持**（否则必然伴随排空） |
| ③ 帧发生器**从来没有**产生过有效帧 | **不成立，不能下此结论** |

③ 不能成立，因为 count 不降至少有四种解释，本证据无法区分：

- 帧发生器确实没有真正运行；
- 帧发生器短暂运行，但**命令引擎**没有正常消费（frame 与 command engine 是两个状态，不是同一个）；
- 帧在跑，但命令因总线/从设备状态或执行前置条件无法完成；
- FIFO 计数的硬件语义与"被消费即减 1"的假设存在偏差。

**因此本轮结论的正确表述是**：

> E3-A3 的 FIFO 计数守恒否定了"轮询看到 `0x014.bit0=1` 即代表 SoundWire 已恢复正常"这一解释；现有证据更支持命令 FIFO 未发生有效净排空，但**尚不能仅凭该结果区分「帧发生器未运行」与「命令引擎未正常消费」**。

#### 一处必须记录的账目异常（校验备份时发现）

`r0` 与 `r1` 的 `0x30C[12:8]` **都是 13**，而两份 dump 的自由计数 `[20:16]` 恰好前进一格（`0x1e → 0x10` 回绕），即**恰好一次 suspend 的事件跨度**。同样的跨度在 `r1→r2` 产生了 `+1`（13→14）。

⇒ **"每次 suspend 恰好 +1"是高概率而非严格成立**：至少有一格净增为 0。源码侧 `sdw_bus_clk_stop()` 是无条件广播（`clock_stop_not_supported` 在 probe 即固定为 `false`），所以这一格要么"广播没写进去"、要么"写进去又被消费 1 条"，本数据无法区分（详见 `docs/v74d-evidence-backup.md` §4）。

这条异常**不改变**主序列与 8/8 溢出对应关系，但**要求**把结论写成"未发生**有效净排空**"，而不是"每轮必 +1 且从不消费"。

*限制条件（必须写在明处）*：该推断依赖"E3-A 期间没有其他写入者"。§3.1 已证明本驱动的写点只有两个，且 §3.3 证明每次 suspend 恰好 1 条（`prep_clk_stop` 与 `exit_clk_stop` 对本板 codec 都是 0 条，与 slave 是否 ATTACHED 无关）。唯一还能大量写入的是**从设备驱动的 `regcache_sync` 回放**（见 §3.2 注），它只在 codec 被唤醒时发生。E3-A3 的逐轮增量稳定为 +1（12 轮里没有一次出现跳变），说明该窗口内 codec 未被唤醒，故可排除。**若将来出现"某轮 count 跳了 N 条"，第一嫌疑就是这次 `regcache_sync`。**

> 注意：以上全部推论的证据来源是 **Linux CPU 驱动**的源码与 MMIO 读数。ADSP、LPASS 固件、其它执行环境或硬件状态机对 `0x014` / FIFO 的影响，不能因为 Linux 源码 grep 不到就被排除。

---

## 3. 任务 B：CMD FIFO 的写入与消费

### 3.1 写入点：只有两处

`grep -n "reg_write("` 共 40 处，其中落在 CMD FIFO 区的只有两个：

| 行号 | 目标寄存器 | 谁调用 | 说明 |
|---|---|---|---|
| `:505` | `SWRM_REG_CMD_FIFO_WR_CMD` = `0x300` | `qcom_swrm_cmd_fifo_wr_cmd()` ← `qcom_swrm_xfer_msg()`（写消息） | 唯一的写命令通道 |
| `:545` | `SWRM_REG_CMD_FIFO_RD_CMD` = `0x304` | `qcom_swrm_cmd_fifo_rd_cmd()` ← `qcom_swrm_xfer_msg()`（读消息） | 读命令**也占用同一个 count 字段**（见 `:537-540` 注释："read will also increase write fifo cnt"） |

其余 38 处全部落在其它区域（中断 `0x204/0x208/0x210`、`0x314`、`0x500`、`0x101C`、`0x1044`、`0x1048`、`0x1124+`、`0x008`、`0x018`）。

**结论 B-1：没有第三个写点。** 特别确认：中断处理里那两处 FLUSH 写的是 `0x308`（`SWRM_CMD_FIFO_CMD`），不是 FIFO 本体，不改变 count 之外的状态（而是把 FIFO 清空——见 §3.5）。

### 3.2 每条路径产生多少条命令

| 路径 | 命令条数 | 依据 |
|---|---|---|
| 单字节写（含广播 `CLK_STP_NOW`） | 1 | `:992-998` 按字节循环 |
| 多字节写消息 | **= 消息长度** | `:992` `for (i = 0; i < msg->len; i++)` 逐字节调一次 `wr_cmd` |
| 读消息 | 1 条 / 每次 `rd_cmd`（长度上限 `QCOM_SWRM_MAX_RD_LEN = 0x1`，`:980-981` 会切成多次） | `:979-990` |
| 从设备 codec 的 `regcache_sync` 回放 | **= 脏寄存器个数**，一次性批量 | 见下注 |

> **注（重要，但不属本故障）**：`tx_macro_runtime_resume()` 与 `wcd938x` 的 runtime resume 都会 `regcache_sync()`，一次回放可以把几十上百条写命令灌进 FIFO。这是"除 `CLK_STP_NOW` 之外"最大的潜在写入源。本轮实测每轮稳定 +1，说明 E3-A3 期间 codec 没有被唤醒（TX slave 处 UNATTACHED）。但要注意：`regcache_sync()` 的返回值在这两个驱动里都没有被检查，**排空失败会静默丢失从设备寄存器写入**。

### 3.3 "每次 suspend 恰好 +1" 的代码侧证明

一条 autosuspend 周期里会碰总线的只有 `swrm_runtime_suspend()` 里的三个调用（`:1785` `:1791`）与 `swrm_runtime_resume()` 里的一个（`:1761`）。逐个算：

| 调用 | 对本板产生的命令数 | 证明 |
|---|---|---|
| `sdw_bus_prep_clk_stop()`（`:1785`） | **0** | ① `wcd938x-sdw.c` **没有实现 `ops->clk_stop`**，`sdw_slave_clk_stop_callback()`（`bus.c:958-977`）在无回调时直接 `ret = 0`；② codec 的 `simple_clk_stop_capable = true`（`wcd938x-sdw.c:1188`），于是 `sdw_slave_clk_stop_prepare()`（唯一会写 `SCP_SYSTEMCTRL` 的地方，`bus.c:1092`）被 `if (!slave->prop.simple_clk_stop_capable)` 跳过 |
| `sdw_bus_clk_stop()`（`:1791`） | **1** | `bus.c:1162` `sdw_bwrite_no_pm(BROADCAST, SDW_SCP_CTRL, CLK_STP_NOW)`，单字节 → 1 条 |
| `sdw_bus_exit_clk_stop()`（`:1761`，resume 侧） | **0** | 同 ①：callback 为空 + `simple_clk_stop_capable` ⇒ 不写 `SCP_SYSTEMCTRL`，也不进 `sdw_bus_wait_for_clk_prep_deprep()` 的广播读 |
| `swrm_wait_for_wr_fifo_done()`（`:1774`）/ `swrm_wait_for_frame_gen_enabled()`（`:1758`） | **0** | 纯轮询 `reg_read` |

**结论 B-2：每个 autosuspend 周期净 +1，且只 +1。** 这与 E3-A3 的逐轮数据（13→14→15→16→…）逐项吻合，也解释了 E3-A 期间"0 条 overflow"——那时 count 只有 1~12，`< depth(16)` 全部通过。

*限定*：该校验是在**备份时**做的，发现 `r0→r1` 一格净增为 0（§2.7 末）。因此"净 +1"应读作**预期值与主序列**，而非每格恒等；单格反例不影响 16 饱和与溢出对应关系，但说明"从不消费"不是绝对命题。

### 3.4 count 由什么减少

三条观测拼在一起，答案是"**要有帧在跑**"，而不是"时钟在就行"：

| 观测 | 说明 |
|---|---|
| E2 dump：`0x30C = 0x00` 且 `0x014 = 0x01` | 帧在跑 → 命令被发出去 → **即使没有从设备应答，命令也离开 FIFO**（广播 `CLK_STP_NOW` 在无 ATTACHED slave 时被忽略，但已发出） |
| E3-A3：`control=on`（SWR 时钟确定在，`SWR_CLK_EN=1`）、`active` | 9 轮里 count 只从 16 掉到 15 **一次**（R8→R9），其余全部饱和 |
| E3-A3：`0x014 = 0x08`（bit0=0）全部 12 轮 | 帧不在 → 几乎不排空 |

⇒ 排空条件的必要项是"帧发生器在实际发帧"，仅有时钟不够。这也解释了那个唯一的 `-1`：某一次极短的起作用窗口发出了 1 条。

**结论 B-3：帧停 ⇒ FIFO 只进不出 ⇒ 撞到 16 ⇒ 写路径在软件层被拒 ⇒ 硬件从不产生 `WR_CMD_FIFO_OVERFLOW` ⇒ 中断里的 FLUSH 永不执行。闭环成立。**

### 3.5 FLUSH 的全部入口（3 处，不是 1 处）

上一轮我在 v74-C 里写过"唯一能清 FIFO 的 FLUSH 只在中断里"。**这句话是错的**，本轮纠正：

| 行号 | 上下文 | 触发条件 | 对本故障是否可达 |
|---|---|---|---|
| `:562` | `qcom_swrm_cmd_fifo_rd_cmd()` 重试分支 | 读回的 `cmd_id` 与 `rcmd_id` 不匹配，且还有重试次数（`MAX_FIFO_RD_RETRY = 3`） | **仅当有读命令时**。本故障负载只有写，不可达 |
| `:791` | 中断 `BIT(6) WR_CMD_FIFO_OVERFLOW` | 硬件 FIFO 真的溢出过 | **不可达**：写路径在 `:498` 就被拒，`reg_write(0x300)` 从未执行 → 硬件不会溢出 |
| `:800` | 中断 `BIT(7) CMD_ERROR` | 硬件报命令错误 | 未观测到（`0x200` 只有 `BIT(19)+BIT(5)`） |

**结论 B-4：三个 FLUSH 入口对"只有写、且写被软件拒绝"的负载全部不可达 ⇒ 棘轮只进不退。** 这与 E3-A3 实测（16 饱和后 8 轮不动）一致。

### 3.6 两处不对称（本轮新发现）

**① 读命令不做可用性检查（`qcom.c:537-545`）**

```c
	/*
	 * Check for outstanding cmd wrt. write fifo depth to avoid
	 * overflow as read will also increase write fifo cnt.
	 */
	swrm_wait_for_wr_fifo_avail(ctrl);        /* ← 返回值被丢弃 */
	usleep_range(100, 105);
	ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_CMD_FIFO_RD_CMD], val);
```

注释明确说"读也会增加写 FIFO 的计数"，却**不检查返回值就照写**。对比写路径 `:498-499`：

```c
	if (swrm_wait_for_wr_fifo_avail(ctrl))
		return SDW_CMD_FAIL_OTHER;             /* ← 有检查 */
```

这构成一个反直觉的结论：**在 FIFO 已满时，唯一还能往硬件里塞东西并可能触发硬件 `WR_CMD_FIFO_OVERFLOW` 中断（从而走到唯一能自愈的 FLUSH）的，是读路径。** 写路径永远不会。这也意味着"灌一条读命令就能救活 FIFO"在原理上成立——但那属于修复手段，本轮不做。

**② 写失败的原因被改写（`qcom.c:992-998`）**

```c
	} else if (msg->flags == SDW_MSG_FLAG_WRITE) {
		for (i = 0; i < msg->len; i++) {
			ret = qcom_swrm_cmd_fifo_wr_cmd(...);
			if (ret)
				return SDW_CMD_IGNORED;    /* ← SDW_CMD_FAIL_OTHER 被吃掉 */
		}
```

`wr_cmd` 返回的是 `SDW_CMD_FAIL_OTHER`（`:499`，语义是"驱动自己拒绝了"），在这里被统一改写为 `SDW_CMD_IGNORED`（语义是"总线上的从设备忽略了命令"）。上层无法区分"FIFO 满"与"从设备不应答"。v74-D 里我们靠这条区分过 `-EIO` 与 `-22`，本轮要修正一句：**在 `xfer_msg` 这一层，`FAIL_OTHER` 根本出不了这层**。

### 3.7 结论 B

| 问题 | 答案 |
|---|---|
| 除 `CLK_STP_NOW` 还有谁写 WR CMD FIFO | 所有 `sdw_write/sdw_update_bits`（`0x300`）、所有 `sdw_read`（`0x304`，同计一个 count）、以及从设备 `regcache_sync` 的批量回放。**每次 suspend 的净增量恒为 +1** |
| count 由什么减少 | 命令被真正发上总线。要求**帧发生器在实际发帧**；仅 SWR 时钟在不够 |
| 帧停后命令引擎还能消费吗 | 几乎不能：9 轮只减少 1 条。存在极少量的偶发消费，但远小于 1 条/轮 |
| FLUSH 是否只有中断能触发 | **不是**，有 3 处（`:562` `:791` `:800`），但对本故障三处全不可达 |

### 3.8 一个尚未闭合的点：`BIT(19)` 的处理分支是死代码

```c
qcom.c:47   #define SWRM_INTERRUPT_MAX   17
qcom.c:34   #define SWRM_INTERRUPT_STATUS_RMSK   GENMASK(16, 0)
qcom.c:730  for (i = 0; i < SWRM_INTERRUPT_MAX; i++)      /* i 只到 16 */
qcom.c:731      value = intr_sts_masked & BIT(i);
qcom.c:830      case SWRM_INTERRUPT_STATUS_CMD_IGNORED_AND_EXEC_CONTINUED:   /* BIT(19) */
```

双重不可达：① 循环变量只到 16，`i = 19` 永不出现；② `intr_sts_masked = intr_sts & ctrl->intr_mask`（`:727`），而 `intr_mask = GENMASK(16,0)`（`:895`），`BIT(19)` 在掩码阶段就被滤掉。

这解释了一条一直没闭合的现象：E2 读到的 `0x200 = 0x80080020` 里 `BIT(19)` 挂了 280 秒，直到 `4770.64` 一次 `BIT(5)` 事件让 `:849` 的**全量写**（`reg_write(INTERRUPT_CLEAR, intr_sts)`，注意写的是完整 `intr_sts` 而不是 `intr_sts_masked`）把它顺带清掉。

功能上无害（它本来也不会被处理），但它**吃掉了唯一的硬件级诊断信号**——`CMD_IGNORED_AND_EXEC_CONTINUED` 正是"命令被执行但被忽略"的证据。另外，那个 `usleep_range(3500, 3505)`（`:839`）也是死代码，它在中断线程里本会造成 3.5 ms 的延迟。

---

## 4. 任务 C：`0x370 = 0x10`

### 4.1 事实

| 项 | 值 |
|---|---|
| 内核符号定义 | **无**。`grep -rn "0x370\b" drivers/soundwire sound/soc/codecs` 零命中 |
| 内核写入点 | **无**。`qcom.c` 全文没有任何写向 `0x370` 的调用 |
| 观测值 | E2 健康态 `0x00`；E3-A3 全部轮次 `0x10` |
| 变化时机 | 只知道在 E2 之后、E3-A3 之前；中间只有 E3-A 的 12 轮 auto↔on 循环 |

### 4.2 地址算术：它不是状态寄存器那一族的成员

同值组 `0x30C / 0x328 / 0x344 / 0x360` 的步长是 `0x1C`。若把 `0x300` 起按 `0x1C` 分块：

```
块 0: 0x300 .. 0x31B     块 1: 0x31C .. 0x337
块 2: 0x338 .. 0x353     块 3: 0x354 .. 0x36F
块 4: 0x370 .. 0x38B
```

- `0x30C = 块0 + 0x0C`，`0x328 = 块1 + 0x0C`，`0x344 = 块2 + 0x0C`，`0x360 = 块3 + 0x0C` —— 四个块的同一偏移，值完全相同 ⇒ 这四块是同一组状态的镜像/别名。
- `0x370 = 块4 + 0x00`，即"第 5 块的第 0 个寄存器"。

**但"第 5 块"假设与观测矛盾**：如果块 4 也是一个 FIFO 实例，它的状态位（`0x37C`）应当同样读到 16，而实测 `0x37C` 在整个过程中**始终为 0**（E3-A3 的差分里没有它）。所以 `0x370` 更可能是一个**独立的全局寄存器**，恰好落在 `0x1C` 网格的交点上。

### 4.3 四个候选含义与排序

| 排名 | 含义 | 与两样本的符合度 | 反证 |
|---|---|---|---|
| **1** | WR FIFO 的**峰值占用（high-water mark）** | `0x00`（E2 时 count 长期为 0）→ `0x10`（曾达到 16）**完美符合** | 无 |
| **2** | **粘滞"满"标志**（`0x10 = BIT(4)`，"曾经满过"） | 同样完美符合 | 若真是单 bit 标志，E2 的 `0x00` 与现在的 `0x10` 也说得通，无法排除 |
| 3 | 一个**未公开的计数器**（丢弃/重试次数） | 数值 16 与深度巧合，可能只是"饱和到 16" | 若为丢弃计数，应该有更大值 |
| 4 | RD FIFO 的数据窗口（地址落在读窗口内） | 解释了"为什么它不属于状态寄存器族" | 若为数据窗口，值不应稳定为 16 |

### 4.4 判别实验（一次读，不改代码）

`0x370` **不影响主线判断**，但如果只想要一个结论，最省的判别是"**在 count 掉到 4~8 之后读一次**"：

- 读到 **16**（不随 count 变） ⇒ 候选 1（峰值）或候选 2（粘滞标志）成立，二者对诊断都只意味着"曾经满过"，无新信息；
- 读到 **= 当前 count** ⇒ 候选 3，它是另一个计数；
- 读到 **0** ⇒ 它是某种会自清的状态。

三者里只有第一种可能出现，所以**建议：不单独为 `0x370` 做实验**，等下一次有 dump 时顺带看一眼即可。理由：它不能区分任何现有假设，而再次 dump 需要制造一次 resume。

---

## 5. 需要修正的历史结论

| 文档 | 原表述 | 修正 | 依据 |
|---|---|---|---|
| `v74c-swrm-fifo-audit.md` §3 | "唯一能清 FIFO 的 `SWRM_CMD_FIFO_CMD = FLUSH` 只在中断里" | **错。共 3 处**：`qcom.c:562`（读命令重试）、`:791`（`BIT(6)`）、`:800`（`BIT(7)`）。对"只有写"的负载三者仍全不可达，结论方向不变，但论据必须改 | §3.5 |
| `v74d-e3a-frame-gen-irq.md`（E3-A） | "起帧 5/12 成功，成功率 41.7%" | **降级为"5 次在 50 ms 轮询窗口内短暂看到 bit0"**。计数守恒显示这 5 次没有造成任何 FIFO 排空 | §2.7 |
| `v74d-e3a3-fifo-active-sample.md` §6 | P1/P2/P3 三候选并列 | **P2 排除**（软件侧无路径）。剩 P1 / P3 / P4(ADSP) | §2.4 §2.5 §2.6 |
| 同上，§"5/12 成功应降级" | 属推测性建议 | 现在有定量支撑（13 = 1 + 12） | §2.7 |
| `v74d-resume-clk-chain-audit.md` §"分支 B 恢复不完整" | 曾作为"强结构性证据" | **最终措辞**：分支 B 确实比 init 少做 12 步，但 E3-A3 差分证明**配置寄存器全部保留**，问题不在"寄存器被清"，而在"脉冲没让帧起来"。原表述过重，保留"恢复项少"的事实、去掉"因此配置丢失"的因果 | E3-A3 §4 |

---

## 6. 下一步建议（不含任何代码修改）

### 6.1 先做「干净态基线」，不做 E3-A4

当前的 16/16 棘轮态下，任何时序实验都被 FIFO 状态污染（每次 suspend 的广播必然被拒）。所以顺序应当是：

1. 保存证据（`/tmp/e3a3/` 12 份快照、`/tmp/e2-regs.txt`、`e3a3.log`、`e3a.log`）。
2. 重启设备。
3. **不假定 FIFO 已清空**，在运行态验证两个数：`0x30C[12:8]` 与 `0x014[3:0]`。
   - `count = 0` 且 `0x014 = 0x01` ⇒ 干净态，硬件没有"锁死"，问题纯属软件路径缺陷；
   - `count = 0` 但 `0x014 = 0x08` ⇒ 帧发生器**开不起来但 FIFO 是空的**，说明"FIFO 非空"不是起帧失败的原因，故障在起帧本身；
   - `count ≠ 0` ⇒ 硬件/固件层面有残留，需要查 probe 路径与 ADSP 侧。

**这三种结局的区分价值比 E3-A4 更高，而且不需要插桩、不需要制造 resume（首次 dump 的 resume 本身就是 probe 后第一次 resume，是干净样本）。**

### 6.2 然后再做 E3-A4（需要单独授权构建诊断内核）

原方案（T+15 ms / T+215 ms 两次 dump）按你的意见不再采用——两次都在轮询窗口之外。改为**四个插桩点**，只加 `dev_info`，不改任何逻辑：

| # | 位置 | 记录内容 | 目的 |
|---|---|---|---|
| S1 | `:1714` 之后 | `clk_prepare_count(ctrl->hclk)`、`SWR_CONTROL` 读回 | 确认时钟真的开了（不是只加计数） |
| S2 | `:1744` 之前/之后各一次 | `0x1044` 写前值、写后立即读回、`0x014` 读回 | 抓"脉冲是否被接受" |
| S3 | 轮询循环每一跳（`swrm_wait_for_frame_gen_enabled` 内） | 第几跳、`0x014` 值、`0x30C[12:8]` | 抓瞬态：bit0 是"一直 1"还是"某一跳 1" |
| S4 | `:1759` 之后 | `0x014`、`0x30C`、`clk_prepare_count` | 抓"谁把 bit0 清掉"的确切时刻 |

判据：若 S3 显示 bit0 只在某一跳为 1、下一跳即 0 ⇒ P1 坐实（瞬态假象）；若 S3 全部为 0 而 S2 读回说脉冲已被消费 ⇒ "脉冲被吞"；若 S3 有一跳 1 且持续到 S4 之后仍为 1 ⇒ 与实测 `0x08` 矛盾，说明 dump 路径本身有问题（那时要查 `readl` 与 AHB 一致性）。

### 6.3 E3-A2 继续排后

理由不变，且本轮更硬：`swrm_runtime_resume` 内部时序与挂起驻留无任何耦合（`clk_prepare_enable` → 写脉冲 → 轮询，全在函数内），驻留时长只能检验"硬件冷热"这一维；在棘轮态下 count 不会动，这一维根本不可观测。

---

## 7. 证据索引

| 主张 | 源码位置 |
|---|---|
| `0x014` = `COMP_STATUS`，`bit0` = 帧使能 | `qcom.c:26` `:29` `:236` |
| 唯一读点，无写点 | `qcom.c:866`；全树 grep 仅 2 处 |
| 本板走 CPU MMIO，`regmap` 为 NULL | `qcom.c:1548-1566` `:374` `:381` |
| 4 处 `clk_disable_unprepare` | `qcom.c:856` `:1691` `:1701` `:1798` |
| 中断是 threaded + `IRQF_TRIGGER_RISING` | `qcom.c:1627-1631` |
| `SWR_CLK_EN` 写在 `.unprepare` 上 | `lpass-tx-macro.c:2196-2197` `:2166-2175` |
| 写路径有检查、读路径无检查 | `qcom.c:498-499` vs `:541` |
| 写失败原因被改写 | `qcom.c:992-998` |
| FLUSH 三入口 | `qcom.c:562` `:791` `:800` |
| `BIT(19)` 死代码 | `qcom.c:34` `:47` `:730` `:830` |
| `prep_clk_stop` 对本板产生 0 条 | `bus.c:1054-1131`；`wcd938x-sdw.c:1188`（`simple_clk_stop_capable`）；无 `clk_stop` op |
| `clk_stop` 广播 1 条 | `bus.c:1162` |
| `exit_clk_stop` 产生 0 条 | `bus.c:1184-1240` |
| `reset_control_reset(NULL)` 安全 | `drivers/reset/core.c:376-377` |
