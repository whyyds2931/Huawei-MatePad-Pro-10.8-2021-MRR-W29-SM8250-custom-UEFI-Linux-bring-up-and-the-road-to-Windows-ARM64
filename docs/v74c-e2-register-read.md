# v74-C / E2：SWRM 三寄存器核验（结果：三个静态假设全部被否，故障是动态且可自愈的）

- 设备：MRR-W29，v73b 内核（`Image c93edb53…`）——**未改内核、未改 DTS、未重建、未刷机**
- 本轮对控制器**只读**：无寄存器写、无 FLUSH、无 reset、无代码修改
- 唯一写入点：`power/control`（钉 `on`，`trap` 恢复原值 `auto`），实测已复原
- 脚本：`tools/v74c/e2.sh`（1985 B / md5 `23ff0df5…`，设备端一致）
- dump：`/tmp/e2-regs.txt`（18,375 B / 1,489 行，**整轮只做了一次硬件遍历**）
- 关联：`docs/v74c-swrm-fifo-audit.md`、`docs/v74c-e1v5-runtime-pm-isolation.md`

---

## §1 读取前的行为确认（你要求的第 3 项）

| 问题 | 答案 | 依据 |
|---|---|---|
| 读取是否会遍历整个 regmap | **是**。`for (reg = 0; reg <= max_reg; reg += 4)`，`max_reg = 0x1740` → **1489 个寄存器** | qcom.c:1520、:257 |
| 这三个寄存器是否允许安全读取 | 可以。读路径是裸 `readl(ctrl->mmio + reg)`，无写、无 FLUSH、无 reset | qcom.c:1531-1537 |
| 是否存在 clear-on-read | **不存在**。该 IP 是写清除：handler 先读 `INTERRUPT_STATUS`，再单独写 `INTERRUPT_CLEAR` | qcom.c:845-847 |
| 读取期间是否调用额外恢复操作 | 只有进出的 `pm_runtime_get_sync()` / `mark_last_busy` + `put_autosuspend()` | qcom.c:1509-1527 |

**因此处理方式**：先把 `control` 钉成 `on`（`put_autosuspend` 无法触发挂起，读取即变成 PM 惰性），然后**只读一次**，把整份 dump 落到 `/tmp/e2-regs.txt`，后续所有分析都在这个文件上做——**没有第二次硬件遍历**。

实测验证了这一点：`OVERFLOW_BEFORE=15` → `OVERFLOW_AFTER_PIN=15` → `OVERFLOW_AFTER_READ=15`，读取本身没有产生任何新事件。

路径：`/sys/kernel/debug/soundwire/master-3-0/qualcomm-sdw/qualcomm-registers`。`master-3-0` 即 3230000（TX）：DTS 中 `&swr2` 的子节点 `wcd9380-tx@0,3` unique id 为 3，内核打印的 slave 名为 `sdw:3:0:0217:010d:00:3`，与 bus 3 对应。

---

## §2 三个目标寄存器

| 地址 | 寄存器 | 原始值 | 解码 |
|---|---|---|---|
| `0x100` | `COMP_PARAMS` | **`0x036840C1`** | dout=`1`、din=`6`、**WR_FIFO_DEPTH=`16`**、RD_FIFO_DEPTH=`16` |
| `0x30C` | `CMD_FIFO_STATUS` | **`0x00`** | 写 FIFO 计数=`0`、读 FIFO 计数=`0` |
| `0x004` | `COMP_CFG` | **`0x03`** | `ENABLE`=1、`IRQ_PULSE`=1 |

`0x036840C1` 逐位：

```
bit19..16 = 1000   bit15..12 = 0100   bit11..8 = 0000   bit7..4 = 1100   bit3..0 = 0001
[4:0]   DOUT           = 0b00001 = 1
[9:5]   DIN            = 0b00110 = 6
[14:10] WR_FIFO_DEPTH  = 0b10000 = 16
[19:15] RD_FIFO_DEPTH  = 0b10000 = 16
[23:20] 未使用         = 0b0110  = 6
```

**这里有一个可以互证的细节**：`[9:5]=6`、`[4:0]=1` 正好等于 probe 时那条 mismatch 日志里的 "controller din=6 / dout=1"（`logs/v73b-dmesg.log:540-541`）。这证明 **probe 时读到的就是同一个 `0x036840C1`**，因此 `ctrl->wr_fifo_depth` 在 probe 时被赋值为 **16**，不是 0，也不存在"读早了/读错了"。

---

## §3 三个静态假设全部被否

### H-4（`wr_fifo_depth == 0`）：**否**

深度是 **16**。判据 `fifo_outstanding_cmds < ctrl->wr_fifo_depth` 是 `count < 16`，不是 `count < 0`。E1.5 里我基于"棘轮模型要求 depth ≤ 1"把 H-4 推到最高优先级——这条推理**结论正确（棘轮模型确实不成立），但指向错了**：深度不是 0，那么"第一次写就必然失败"就不能用 `0==0` 解释，必须回到"那一刻 `count` 确实 ≥16"。

### H-5（`COMP_CFG.ENABLE == 0`）：**否**

`0x004 = 0x03`，`ENABLE` 位是 1。控制器是使能的。

### H-3（FIFO 锁死、分支 B 无法自愈）：**否**

`0x30C = 0x00`，FIFO 是**空的**；且此后 460 秒内没有任何新报错（`4436.34` 之后到 `4894.98` 一直是 15 条）。

关键是：**它自己恢复了**。如果它真的锁死在 `count == 16`，那么它不可能在没有成功写过一条命令、也没有 reset 的情况下回到 0。唯一解释是**命令引擎后来跑起来，把积压的命令消费掉了**。

⇒ 这不是"死锁"，是"**起帧前的窗口期**"。

### 附带：H-1 的"配置丢失"变体也被否

分支 B 的 resume **不写**这些寄存器，如果它们真的在 suspend 时丢失，现在读到的应该是 0。实际是：

| 地址 | 寄存器 | 值 | 结论 |
|---|---|---|---|
| `0x314` | `CMD_FIFO_CFG` | `0x80000007` | retries=7 + CONTINUE_EXEC_ON_CMD_IGNORE，**完整保留** |
| `0x101C` | `MCP_FRAME_CTRL` bank0 | `0x0F` | rows 索引 1（50 行）、cols 索引 7（16 列），**完整保留** |
| `0x500` | `ENUMERATOR_CFG` | `0x01` | **完整保留** |
| `0x1048` | `MCP_CFG` | `0x3FFF00` | no-pings 字段在，**完整保留** |
| `0x000` | `COMP_HW_VERSION` | `0x01050001` | v1.5.1，与 DTS `qcom,soundwire-v1.5.1` 一致 |

**⇒ 寄存器跨 suspend 完整保留，"掉电丢配置"的模型不成立。** 分支 B 虽然只恢复 1 项，但由于硬件自留，它事实上够用——这一点我之前判断过重了。

---

## §4 两个新发现（本轮 dump 与 `/proc/interrupts` 的副产品）

### 4.1 `COMP_STATUS = 0x01`：帧发生器**现在是开着的**

`0x014 = 0x01` → `SWRM_FRM_GEN_ENABLED` 位为 1。

而 E1.5 里同一条路径在 `4431.4448` 判定为**未启动**。同一个控制器、同一条 resume 分支，一次失败一次成功 ⇒ **resume 的起帧是不可靠的、概率性的**，不是"永远起不来"。

这与 swr1（RX）7/7 全失败形成对比：TX 偶发成功，RX 从不成功。两个 master 的差别不在代码路径，而在各自 macro 的时钟/上电时序。

### 4.2 `INTERRUPT_STATUS = 0x80080020`：两个状态位长期挂起未清

| 位 | 定义 | 含义 |
|---|---|---|
| BIT(19) | `CMD_IGNORED_AND_EXEC_CONTINUED` | **有命令被发出、被 slave 忽略，引擎继续执行** |
| BIT(5) | `RD_FIFO_UNDERFLOW` | **读命令被弹出但没有数据** |
| BIT(31) | 驱动未定义 | — |

BIT(19) 是**硬件级的证据**：命令确实被执行过，只是 slave 没应答。它同时说明命令引擎是活的——这与"H-3 引擎停摆"再次矛盾。

更值得注意的是**这两个位挂起的时间**：dump 时（约 `4490`）它们就在；直到 `4770.640780` 才被处理掉：

```
[4770.640780] qcom_swrm_irq_handler: SWR read FIFO underflow fifo status 0x0
```

**中间隔了约 280 秒没有中断进来。** 原因在 `/proc/interrupts`：

```
164:  11 ... GICv3 330 Edge  soundwire     (swr1)
165:  12 ... GICv3 329 Edge  soundwire     (swr2)
```

- 两条都是 **Edge** —— DTS 写的是 `IRQ_TYPE_LEVEL_HIGH`（sm8250.dtsi:2724/2770），被驱动的 `IRQF_TRIGGER_RISING`（qcom.c:1629）覆盖了；
- 整个 4900 秒 uptime 里 swr2 只进了 **12 次**中断；
- 状态位一直挂着不清，但电平型源被当成边沿采样 → **挂起期间不会再产生新边沿**，中断就这样丢了。

后果是具体的：`complete(&ctrl->broadcast)` 收不到 → `sdw_bus_clk_stop()` 的广播必然 100ms 超时 → `-ENODATA` → 被 suspend 白名单吞掉（这也解释了为什么日志里从没出现 `ClockStopNow Broadcast msg failed`）；同时中断里的 `SWRM_CMD_FIFO_FLUSH` 恢复路径也永远不会执行。

### 4.3 一个需要更正的说法

中断使能没有异常。`0x204 = 0x1FFFF` 是 `INTERRUPT_MASK`（`SWRM_INTERRUPT_STATUS_RMSK = GENMASK(16,0)`），`0x210 = 0x1FFFF` 是 `CPU_EN`，两者都是全开；`0x208 = 0x00` 是 `INTERRUPT_CLEAR`（写 1 清除，读回 0 属正常）。我中途一度把 0x204/0x208 的语义对调了，已按 `qcom.c:69-72` 更正。

---

## §5 修正后的假设排序

| 排名 | 假设 | 状态 |
|---|---|---|
| ~~H-4~~ | `wr_fifo_depth == 0` | **否**（=16） |
| ~~H-5~~ | `COMP_CFG.ENABLE == 0` | **否**（=1） |
| ~~H-3~~ | FIFO 锁死、分支 B 无法自愈 | **否**（已自行清空，460s 无新报错） |
| ~~H-1b~~ | suspend 后配置丢失 | **否**（六项配置全部保留） |
| **H-8（新，最高）** | **resume 的起帧时序竞争**：`clk_prepare_enable(hclk)` 之后只 `usleep_range(100,105)` 就写 `MCP_BUS_CTRL`；`SWRM_MCP_BUS_CLK_START` 是自清脉冲（`0x1044` 读回 0）。若脉冲早于 macro MCLK 在 SWRM 侧稳定，脉冲丢失，帧发生器不起 | 与全部观测一致：TX 概率性成败、RX 全败、`COMP_STATUS` 时 0 时 1、命令堆积后又能自行排空 |
| **H-9（新，高）** | **边沿触发导致中断丢失**：状态位长期挂起不清，电平源被当边沿采样，`broadcast` 完成信号丢失、FLUSH 恢复路径不执行 | `/proc/interrupts` 12 次/4900s；BIT(19)+BIT(5) 挂起 280s；无 `CMD ignored` 日志 |
| H-2' | 报错来自 suspend 广播 | 已证实（E1.5 O3），但它是 H-8/H-9 的**后果**，不是原因 |

**压缩后的一句话**：静态配置完全正确；故障发生在 resume 之后、链路真正起帧之前的那段窗口里——命令写进去了但没人消费、中断又因边沿触发而丢失，于是 `count` 顶到 16 触发 `write overflow`；等到帧发生器终于起来，积压命令被消费并被 slave 忽略（BIT 19），系统自行恢复。

---

## §6 下一步提案（需授权）

按你的 E3 定义（区分 suspend 与 resume），现在可以做得更精确：**不需要再读寄存器，也不需要改代码**。

**E3-A（建议先做，纯 sysfs，可回退）**：连续 10 轮 `auto → on → auto`，每轮只记录三件事：

1. 本轮 `echo on` 后是否出现 `link failed to connect`（resume 起帧成败）；
2. `/proc/interrupts` 里 swr2 的计数增量（中断是否丢失）；
3. `write overflow` 计数增量 + 恢复 `auto` 后 3.5s 再读一次（区分 resume 期与 suspend 期的报错）。

预期：如果 10 轮里起帧成功率既不是 0% 也不是 100%，H-8 直接坐实；如果中断计数远小于状态位出现次数，H-9 坐实。两个都能独立成立，且**不引入任何新软件变量**。

**E3-B（仅在 A 支持 H-8 之后）**：诊断内核，只在 resume 里加一条日志，记录 `MCP_BUS_CTRL` 写入后立即读回的值、`COMP_STATUS` 在 100µs / 1ms / 10ms / 50ms 四个时点的值。这需要构建，属于新变量，单独一轮。

---

## §7 本轮做了什么 / 没做什么

**做了**：一次硬件遍历（1489 寄存器）、离线分析、`/proc/interrupts` 只读、两次状态查询。

**没做**：没有写任何寄存器；没有 FLUSH；没有 reset；没有改一行内核；没有改 DTS；没有重建；没有刷机；没有连续多次读取；没有动 `serial-pull-b64.ps1`（按你的要求推迟）。

**现场状态**：`control=auto`、`runtime_status=suspended`、`write overflow` 计数 **15**（E2 全程未增加）、mixer control 仍为 1。`/tmp/e2-regs.txt` 保留在设备上，后续可直接 grep，无需再次访问硬件。
