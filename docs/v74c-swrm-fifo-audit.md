# v74-C：SWRM TX 写命令 FIFO 审计（只读，未改一行代码）

- 审计对象：`drivers/soundwire/qcom.c`（1838 行，`49876c1e13926de8cd3b7c45655765c4`）、`drivers/soundwire/bus.c`
- 主机：MRR-W29，`3210000.soundwire`（RX macro master，label RX）、`3230000.soundwire`（TX macro master，label TX）
- 本轮**没有刷机、没有写设备、没有读 `qualcomm-registers`**（该 debugfs 的 `show` 会 `pm_runtime_get_sync`，见 qcom.c:1511）
- 输出：本报告。下一轮的最小实机实验在 §6，需要单独授权。

> **后续进展**：§6.2 的 E1.5 已于同日执行完毕，结果见 `docs/v74c-e1v5-runtime-pm-isolation.md`（命中结局 C，
> 并额外拿到两条单变量隔离证据；本报告 §5.1 中 H-4 的反对证据已据此撤回）。

---

## §0 摘要（先看这一页）

### 0.1 两条口径修正（比结论本身更重要）

**修正一：`err write overflow` 不是"FIFO 满了"，它在驱动里的判据是 `count == wr_fifo_depth`（恰好相等）。**

```c
/* qcom.c:429-453 */
do {
        ctrl->reg_read(ctrl, CMD_FIFO_STATUS, &value);
        fifo_outstanding_cmds = FIELD_GET(SWRM_WR_CMD_FIFO_CNT_MASK, value);
        if (fifo_outstanding_cmds < ctrl->wr_fifo_depth)
                return 0;                              /* 有空间 */
        usleep_range(500, 510);
} while (fifo_retry_count--);                          /* 31 次 ≈ 15.5ms */

if (fifo_outstanding_cmds == ctrl->wr_fifo_depth) {    /* 恰好相等才报 */
        dev_err_ratelimited(ctrl->dev, "%s err write overflow\n", __func__);
        return -EIO;
}
```

这个判据在 `wr_fifo_depth == 0` 时对**空 FIFO** 也成立（`0 == 0`）。也就是说，这条日志**同时兼容"FIFO 真的满"和"驱动根本没敢写进去"两种截然相反的状态**，不能拿它当"硬件不消费命令"的证据。

**修正二：这条日志在 `swrm_wait_for_wr_fifo_avail()` 里，位置在 `reg_write(CMD_FIFO_WR_CMD)` **之前**（qcom.c:498-505）。报错即代表"一条命令都没写进 FIFO"。**

所以 v74-B/E1 里"12/12 次 FIFO 都不排空"这个说法在措辞上不成立——**没有写进去的东西谈不上"不排空"**。正确的说法是"12/12 次写请求在软件阶段就被拒绝了"。这两种情况的根因完全不同，必须分开。

### 0.2 本轮在源码里找到的三个结构性事实

| 编号 | 事实 | 位置 | 后果 |
|---|---|---|---|
| **S1** | `wr_fifo_depth` 只在 `qcom_swrm_init()` **末尾**从 `SWRM_COMP_PARAMS[14:10]` 读一次；resume 的 else 分支**不重读** | qcom.c:951-956 / 1732-1764 | 深度值一旦是 0 或与硬件不符，之后永远错 |
| **S2** | resume 的 else 分支**不发任何 SoundWire 命令**。`sdw_bus_exit_clk_stop()` 对 `simple_clk_stop_capable` 的 slave 只调回调、不做总线传输（wcd938x 设了 `simple_clk_stop_capable = true`） | qcom.c:1761 / bus.c:1195-1246 / wcd938x-sdw.c:1188 | 恢复路径无法"写一条命令自证引擎已恢复"；也说明**所有** `write overflow` 都不可能来自 resume |
| **S3** | 全系统唯一"每次 runtime suspend 必发一条命令"的地方，是 `swrm_runtime_suspend()` → `sdw_bus_clk_stop()` 的广播 `SCP_CTRL = CLK_STP_NOW` | qcom.c:1791 → bus.c:1162 → qcom.c:481 | FIFO 的填充来源是 **suspend**，不是 capture |

**S3 已被日志时间戳部分证实**（§5.2）：13 条报错按 3.3–4.6 s 的间隔成簇，其中 **8 条**严格落在这个间隔上，几乎等于 `pm_runtime_set_autosuspend_delay(dev, 3000)`；另 5 条是各簇首条，与人工 open 同刻，尚不能排除。

### 0.3 结论

`3230000.soundwire` 当前处于一个**只在 else 分支上无法自愈的闭锁状态**：FIFO 计数停在 `wr_fifo_depth`，驱动此后拒绝一切写；唯一能清 FIFO 的代码（`SWRM_CMD_FIFO_CMD = FLUSH`）只在中断处理里，而中断是**边沿触发**且状态位只在 handler 内清——一旦漏掉一次边沿，就再也没有清的机会。真正能让它复原的是 `clock_stop_not_supported == true` 那条分支里的 `SWRM_COMP_SW_RESET` + 完整 `qcom_swrm_init()`，而我们这块板走的是 else 分支。

**但"第一次是怎么锁上的"仍未定论**，候选见 §5，彼此互斥，用 §6 的一组观测即可判定。

---

## §1 四段源码（逐行审计底稿）

### 1.1 `qcom_swrm_init()` — qcom.c:880-959

```c
static int qcom_swrm_init(struct qcom_swrm_ctrl *ctrl)
{
        u32 val;

        /* Clear Rows and Cols */
        val = FIELD_PREP(SWRM_MCP_FRAME_CTRL_BANK_ROW_CTRL_BMSK, ctrl->rows_index);
        val |= FIELD_PREP(SWRM_MCP_FRAME_CTRL_BANK_COL_CTRL_BMSK, ctrl->cols_index);

        reset_control_reset(ctrl->audio_cgcr);                       /* ① 本平台 NULL，空操作 */

        ctrl->reg_write(ctrl, SWRM_MCP_FRAME_CTRL_BANK_ADDR(0), val); /* ② 行/列 */

        /* Enable Auto enumeration */
        ctrl->reg_write(ctrl, SWRM_ENUMERATOR_CFG_ADDR, 1);           /* ③ 自动枚举 */

        ctrl->intr_mask = SWRM_INTERRUPT_STATUS_RMSK;
        /* Mask soundwire interrupts */
        if (ctrl->version < SWRM_VERSION_2_0_0)
                ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_MASK_ADDR],
                                SWRM_INTERRUPT_STATUS_RMSK);          /* ④ 中断掩码 */

        /* Configure No pings */
        ctrl->reg_read(ctrl, SWRM_MCP_CFG_ADDR, &val);
        u32p_replace_bits(&val, SWRM_DEF_CMD_NO_PINGS, SWRM_MCP_CFG_MAX_NUM_OF_CMD_NO_PINGS_BMSK);
        ctrl->reg_write(ctrl, SWRM_MCP_CFG_ADDR, val);                /* ⑤ no-pings */

        if (ctrl->version == SWRM_VERSION_1_7_0) {
                ctrl->reg_write(ctrl, SWRM_LINK_MANAGER_EE, SWRM_EE_CPU);
                ctrl->reg_write(ctrl, SWRM_MCP_BUS_CTRL,
                                SWRM_MCP_BUS_CLK_START << SWRM_EE_CPU);
        } else if (ctrl->version >= SWRM_VERSION_2_0_0) {
                ctrl->reg_write(ctrl, SWRM_LINK_MANAGER_EE, SWRM_EE_CPU);
                ctrl->reg_write(ctrl, SWRM_V2_0_CLK_CTRL,
                                SWRM_V2_0_CLK_CTRL_CLK_START);
        } else {
                ctrl->reg_write(ctrl, SWRM_MCP_BUS_CTRL, SWRM_MCP_BUS_CLK_START); /* ⑥ v1.5.1 走这里 */
        }

        /* Configure number of retries of a read/write cmd */
        if (ctrl->version >= SWRM_VERSION_1_5_1) {
                ctrl->reg_write(ctrl, SWRM_CMD_FIFO_CFG_ADDR,
                                SWRM_RD_WR_CMD_RETRIES |
                                SWRM_CONTINUE_EXEC_ON_CMD_IGNORE);    /* ⑦ 0x7 | BIT(31) */
        } else {
                ctrl->reg_write(ctrl, SWRM_CMD_FIFO_CFG_ADDR,
                                SWRM_RD_WR_CMD_RETRIES);
        }

        /* COMP Enable */
        ctrl->reg_write(ctrl, SWRM_COMP_CFG_ADDR, SWRM_COMP_CFG_ENABLE_MSK);   /* ⑧ 使能 */

        /* Set IRQ to PULSE */
        ctrl->reg_write(ctrl, SWRM_COMP_CFG_ADDR,
                        SWRM_COMP_CFG_IRQ_LEVEL_OR_PULSE_MSK);                 /* ⑨ 注意：此处清掉了 ⑧ */

        ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_CLEAR],
                        0xFFFFFFFF);                                           /* ⑩ 全清 */

        /* enable CPU IRQs */
        if (ctrl->mmio) {
                ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_CPU_EN],
                                SWRM_INTERRUPT_STATUS_RMSK);                   /* ⑪ */
        }

        /* Set IRQ to PULSE */
        ctrl->reg_write(ctrl, SWRM_COMP_CFG_ADDR,
                        SWRM_COMP_CFG_IRQ_LEVEL_OR_PULSE_MSK |
                        SWRM_COMP_CFG_ENABLE_MSK);                             /* ⑫ 最终态 */

        swrm_wait_for_frame_gen_enabled(ctrl);                                 /* ⑬ 返回值忽略 */
        ctrl->slave_status = 0;
        ctrl->reg_read(ctrl, SWRM_COMP_PARAMS, &val);                          /* ⑭ */

        if (ctrl->version >= SWRM_VERSION_3_1_0)
                ctrl->wr_fifo_depth = FIELD_GET(SWRM_V3_COMP_PARAMS_WR_FIFO_DEPTH, val);
        else
                ctrl->wr_fifo_depth = FIELD_GET(SWRM_COMP_PARAMS_WR_FIFO_DEPTH, val); /* ⑮ */

        return 0;                                                              /* 恒定 0 */
}
```

要点：
- **`wr_fifo_depth` 是 init 的最后一步（⑮），任何 init 中途的失败都不会暴露**（函数恒 `return 0`）。
- ⑧⑨⑫ 三次写 `COMP_CFG`：中间那次把 `ENABLE` 清零了 100µs 左右，最终态是 `PULSE | ENABLE`。**这是一次真实的"使能抖动"**，在 probe 时无害，但如果有人在运行中重跑 init，会让 COMP 短暂失能。
- ⑬ 帧同步失败**不阻断**，仍然继续读 COMP_PARAMS 并返回 0。

### 1.2 `swrm_runtime_suspend()` — qcom.c:1769-1808

```c
static int __maybe_unused swrm_runtime_suspend(struct device *dev)
{
        struct qcom_swrm_ctrl *ctrl = dev_get_drvdata(dev);
        int ret;

        swrm_wait_for_wr_fifo_done(ctrl);                       /* ← 返回值丢弃，最多等 15.5ms */
        if (!ctrl->clock_stop_not_supported) {
                /* Mask bus clash interrupt */
                ctrl->intr_mask &= ~SWRM_INTERRUPT_STATUS_MASTER_CLASH_DET;
                if (ctrl->version < SWRM_VERSION_2_0_0)
                        ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_MASK_ADDR],
                                        ctrl->intr_mask);
                ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_CPU_EN],
                                ctrl->intr_mask);
                /* Prepare slaves for clock stop */
                ret = sdw_bus_prep_clk_stop(&ctrl->bus);
                if (ret < 0 && ret != -ENODATA) {
                        dev_err(dev, "prepare clock stop failed %d", ret);
                        return ret;             /* ← 早退：intr_mask 已被改，留下不一致 */
                }

                ret = sdw_bus_clk_stop(&ctrl->bus);   /* ← 广播写 1 字节，唯一命令源 */
                if (ret < 0 && ret != -ENODATA) {
                        dev_err(dev, "bus clock stop failed %d", ret);
                        return ret;
                }
        }

        clk_disable_unprepare(ctrl->hclk);      /* ← iface = macro mclk，只 gate 时钟，不做掉电/复位 */
        usleep_range(300, 305);

        if (ctrl->wake_irq > 0) { ... }

        return 0;
}
```

要点：
- `swrm_wait_for_wr_fifo_done()` 结果被丢：**在命令未排空时 suspend 照常继续**，然后 gate 时钟。
- `sdw_bus_clk_stop()` 的 1 字节广播写 → `qcom_swrm_cmd_fifo_wr_cmd()` → 先过 `swrm_wait_for_wr_fifo_avail()`。**这里就是日志的来源**。
- 两个 `-ENODATA` 白名单意味着：**写失败 = 命令被忽略 = "没有 slave 响应"= 可以接受**，suspend 静默成功。实测日志里没有 `ClockStopNow Broadcast msg failed`（bus.c:1166），正是这条路径的直接证据。
- 全程**没有任何掉电 / reset / power-domain 操作**：`ctrl->audio_cgcr` 在本平台为 NULL（`swrm_v1_5_data` 没有 `sw_clk_gate_required`，qcom.c:261-266），`reset_control_reset(NULL)` 是空操作。

### 1.3 `swrm_runtime_resume()` — qcom.c:1704-1767

```c
static int __maybe_unused swrm_runtime_resume(struct device *dev)
{
        struct qcom_swrm_ctrl *ctrl = dev_get_drvdata(dev);
        int ret;

        if (ctrl->wake_irq > 0) { ...disable wake irq... }

        clk_prepare_enable(ctrl->hclk);                     /* ← 返回值忽略 */

        if (ctrl->clock_stop_not_supported) {               /* 分支 A：完整恢复，本板不走 */
                reinit_completion(&ctrl->enumeration);
                ctrl->reg_write(ctrl, SWRM_COMP_SW_RESET, 0x01);   /* 控制器软复位 */
                usleep_range(100, 105);

                qcom_swrm_init(ctrl);                               /* ← 完整 init，含 CMD_FIFO_CFG / COMP_CFG / 重读深度 */

                usleep_range(100, 105);
                if (!swrm_wait_for_frame_gen_enabled(ctrl))
                        dev_err(ctrl->dev, "link failed to connect\n");

                /* wait for hw enumeration to complete */
                wait_for_completion_timeout(&ctrl->enumeration, msecs_to_jiffies(TIMEOUT_MS));
                qcom_swrm_get_device_status(ctrl);
                sdw_handle_slave_status(&ctrl->bus, ctrl->status);
        } else {                                            /* 分支 B：本板走这里 */
                reset_control_reset(ctrl->audio_cgcr);      /* NULL → 空操作 */

                if (ctrl->version == SWRM_VERSION_1_7_0) {
                        ...
                } else if (ctrl->version >= SWRM_VERSION_2_0_0) {
                        ...
                } else {
                        ctrl->reg_write(ctrl, SWRM_MCP_BUS_CTRL, SWRM_MCP_BUS_CLK_START); /* 只做这一件 */
                }
                ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_CLEAR],
                        SWRM_INTERRUPT_STATUS_MASTER_CLASH_DET);   /* 只清 clash，不清别的 */

                ctrl->intr_mask |= SWRM_INTERRUPT_STATUS_MASTER_CLASH_DET;
                if (ctrl->version < SWRM_VERSION_2_0_0)
                        ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_MASK_ADDR],
                                        ctrl->intr_mask);
                ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_INTERRUPT_CPU_EN],
                                ctrl->intr_mask);

                usleep_range(100, 105);
                if (!swrm_wait_for_frame_gen_enabled(ctrl))
                        dev_err(ctrl->dev, "link failed to connect\n");

                ret = sdw_bus_exit_clk_stop(&ctrl->bus);    /* 对 simple_clk_stop_capable：0 条总线传输 */
                if (ret < 0)
                        dev_err(ctrl->dev, "bus failed to exit clock stop %d\n", ret);
        }

        return 0;                                           /* ← 恒定 0 */
}
```

要点：
- 两个分支打印**完全相同**的 `link failed to connect`，日志无法区分走的是哪条。
- 本板走分支 B 的判据见 §2.0（`clock_stop_not_supported` 只在 `qcom_swrm_enumerate()` 里根据 `slave->prop.clk_stop_mode1` 置位，qcom.c:668-674；我们的 DTS 没有 `mipi-sdw-clock-stop-mode1`，见 §2.0）。
- `sdw_bus_exit_clk_stop()` 对 `simple_clk_stop_capable` 的 slave（wcd938x-sdw.c:1188 明确置 true）：只调 `clk_stop` 回调（wcd938x 没实现）、跳过 `sdw_slave_clk_stop_prepare`、跳过等待、只调 POST_DEPREPARE 回调。**零总线传输**。
- `return 0` 抹掉了 `clk_prepare_enable` 失败、帧同步失败、exit_clk_stop 失败三种失败。

### 1.4 `qcom_swrm_cmd_fifo_wr_cmd()` — qcom.c:481-527

```c
static int qcom_swrm_cmd_fifo_wr_cmd(struct qcom_swrm_ctrl *ctrl, u8 cmd_data,
                                     u8 dev_addr, u16 reg_addr)
{
        u32 val;
        int ret = 0;
        u8 cmd_id = 0x0;

        if (dev_addr == SDW_BROADCAST_DEV_NUM) {
                cmd_id = SWR_BROADCAST_CMD_ID;
                val = swrm_get_packed_reg_val(&cmd_id, cmd_data, dev_addr, reg_addr);
        } else {
                val = swrm_get_packed_reg_val(&ctrl->wcmd_id, cmd_data, dev_addr, reg_addr);
        }

        if (swrm_wait_for_wr_fifo_avail(ctrl))          /* ← 日志在这 */
                return SDW_CMD_FAIL_OTHER;

        if (cmd_id == SWR_BROADCAST_CMD_ID)
                reinit_completion(&ctrl->broadcast);

        /* Its assumed that write is okay as we do not get any status back */
        ctrl->reg_write(ctrl, ctrl->reg_layout[SWRM_REG_CMD_FIFO_WR_CMD], val);

        if (ctrl->version <= SWRM_VERSION_1_3_0)
                usleep_range(150, 155);

        if (cmd_id == SWR_BROADCAST_CMD_ID) {
                swrm_wait_for_wr_fifo_done(ctrl);        /* ← 返回值忽略 */
                ret = wait_for_completion_timeout(&ctrl->broadcast,
                                                  msecs_to_jiffies(TIMEOUT_MS));  /* 100ms */
                if (!ret)
                        ret = SDW_CMD_IGNORED;
                else
                        ret = SDW_CMD_OK;
        } else {
                ret = SDW_CMD_OK;                        /* ← 普通写：零等待、零确认 */
        }
        return ret;
}
```

---

## §2 C1：FIFO 的硬件配置从哪里来

### 2.0 前置：本板走哪条 resume 分支（决定后面所有分析）

`clock_stop_not_supported` 的置位条件（qcom.c:666-680）：

```c
ctrl->clock_stop_not_supported = false;          /* 每个枚举到的 dev 重置一次 */
...
if (slave->prop.clk_stop_mode1)
        ctrl->clock_stop_not_supported = true;
```

`prop.clk_stop_mode1` 来自设备树 `mipi-sdw-clock-stop-mode1`（mipi_disco.c:428-431）。我们的 slave 节点（`dts/sm8250-huawei-mrr-w29-common.dtsi:1219-1237`）只写了 `compatible` / `reg` / `qcom,rx-port-mapping`（`qcom,tx-port-mapping`），**没有该属性 → false**。

**⇒ resume 走 else 分支（分支 B），即"不 reset、不重跑 init、只重启总线时钟"。** 这与日志里 `SWRM_COMP_SW_RESET` 后没有出现重新枚举（没有 `Slave status changed` / `sdw` 重新探测）也一致。

### 2.1 `wr_fifo_depth` 是读硬件还是固定值？

**读硬件，但只读一次。**

| 问题 | 答案 |
|---|---|
| 从哪读 | `SWRM_COMP_PARAMS`（0x100），`GENMASK(14,10)`；v3.1.0+ 改 `GENMASK(17,10)` |
| 在哪读 | `qcom_swrm_init()` 最后两行（qcom.c:951-956），**不是** `qcom_swrm_get_port_config()` |
| 读几次 | probe 时 1 次（qcom.c:1663 → init） |
| resume 重读吗 | **不读**。分支 A 因为重跑 init 而间接重读；分支 B 完全不读 |
| 初值 | 0（`devm_kzalloc`），直到 init 跑完才有值 |

**这里有一个真实的判据缺陷**：`swrm_wait_for_wr_fifo_avail()` 的前置条件是 `depth > 0`，代码没有断言。`depth == 0` 时：

- `count < 0` 恒假 → 死等 31 次 ≈ 15.5ms；
- 末尾 `count == depth` → `0 == 0` 成立 → 打印 `err write overflow`；
- 返回 `-EIO` → 上层当作"命令被忽略"。
- **表现与"FIFO 满"在日志上完全无法区分。**

### 2.2 `SWRM_CMD_FIFO_CFG` 在哪里写？

**只有一处**：`qcom_swrm_init()` qcom.c:918-926。

```c
if (ctrl->version >= SWRM_VERSION_1_5_1)
        ctrl->reg_write(ctrl, SWRM_CMD_FIFO_CFG_ADDR,
                        SWRM_RD_WR_CMD_RETRIES | SWRM_CONTINUE_EXEC_ON_CMD_IGNORE);  /* 0x7 | BIT(31) */
```

值 = `0x80000007`。含义：每条命令最多重试 7 次；命令被忽略时继续执行后续命令。**这个寄存器直接决定"命令被忽略后 FIFO 是否继续推进"**，而分支 B 的 resume 从不重写它。

### 2.3 `SWRM_COMP_CFG` / `SWRM_MCP_FRAME_CTRL` / `SWRM_MCP_BUS_CTRL` 的写入点

| 寄存器 | init | suspend | resume 分支 B | 说明 |
|---|---|---|---|---|
| `SWRM_COMP_CFG` (0x04) | 写 3 次（使能 / 脉冲 / 使能+脉冲） | — | **不写** | `ENABLE=BIT(0)` 是**整个 COMP 的总开关**，帧发生器和命令引擎都挂在它下面 |
| `SWRM_MCP_FRAME_CTRL_BANK(0)` (0x101C) | 写 1 次（行/列） | — | **不写** | 行/列决定帧结构 |
| `SWRM_MCP_BUS_CTRL` (0x1044) | v1.5.1 写 `BIT(1)` | — | **写 `BIT(1)`** | 唯一被恢复的一项 |
| `SWRM_CMD_FIFO_CFG` (0x314) | 写 1 次 | — | **不写** | 见 2.2 |
| `SWRM_ENUMERATOR_CFG` (0x500) | 写 1 | — | **不写** | 自动枚举 |
| `SWRM_MCP_CFG` (0x1048, no-pings) | 读改写 | — | **不写** | |
| `SWRM_INTERRUPT_CLEAR` | 写 `0xFFFFFFFF` | — | 只写 `MASTER_CLASH_DET` | **其余挂起状态跨 suspend 保留** |
| `SWRM_INTERRUPT_CPU_EN` | 写 `0x1FFFF` | 写（去掉 clash） | 写（加回 clash） | 对称 |
| `SWRM_INTERRUPT_MASK_ADDR`（<2.0） | 写 `0x1FFFF` | 写 | 写 | 对称 |
| `wr_fifo_depth`（软件变量） | 读 | — | **不读** | 见 2.1 |

**分支 B 只恢复了 1 项硬件配置 + 2 项中断配置，其余 6 项全部依赖"寄存器自留"。**

### 2.4 runtime suspend 会不会让这些配置丢失？

**驱动层面：不会主动清。** suspend 里没有 reset、没有掉电、没有 `SWRM_COMP_SW_RESET`，只做了 `clk_disable_unprepare(ctrl->hclk)`。

**但 `hclk` 是什么必须先说清楚：**

```
sm8250.dtsi:2725-2726   clocks = <&rxmacro>;  clock-names = "iface";
sm8250.dtsi:2774-2775   clocks = <&txmacro>;  clock-names = "iface";
qcom.c:1585             ctrl->hclk = devm_clk_get(dev, "iface");   /* 变量名叫 hclk，实际是 macro 的 mclk 输出 */
```

也就是说 suspend 关掉的是 **LPASS `*_CORE_MCLK`**（经 `q6afecc` 投票），这正是 E1 里 `clk_prepare_count` 0↔1 精确翻转的那个时钟。

**关键缺口：两个 `soundwire@` 节点没有任何 `power-domains` 引用**（sm8250.dtsi:2720-2744 / 2767-2792，只有 `clocks`）。驱动手里**没有任何电源域句柄**，所以：

> SWRM 块的寄存器能否跨 suspend 保留，完全取决于 LPASS 顶层电源域是否被别的使用者（两个 macro、ADSP 固件）维持住 —— 这是**隐式契约**，不是驱动保证的，也没有任何代码在当前平台验证它。

因此"寄存器被掉电清掉"既不能被源码排除，也不能被源码证实。这是本轮**唯一一个必须靠实测才能闭合的分支**（§6 的观测点就是为它设计的）。

### 2.5 resume 分支有没有遗漏必要步骤？

**有，且是结构性的。** 对照 §1.1 的 ①-⑮：

| init 步骤 | 分支 A（完整） | 分支 B（本板） |
|---|---|---|
| ① 控制器 reset | 有（`SWRM_COMP_SW_RESET`） | **无** |
| ② 行/列 | 有 | **无** |
| ③ 自动枚举 | 有 | **无** |
| ④ 中断掩码 | 有 | 部分（只处理 clash） |
| ⑤ no-pings | 有 | **无** |
| ⑥ 总线时钟启动 | 有 | **有**（唯一） |
| ⑦ CMD_FIFO_CFG | 有 | **无** |
| ⑧⑨⑫ COMP_CFG 使能 | 有 | **无** |
| ⑩ 中断全清 | 有 | 只清 1 位 |
| ⑪ CPU_EN | 有 | 部分 |
| ⑬ 帧同步检查 | 有（result 忽略） | 有（result 用上了，仅打印） |
| ⑭⑮ 重读 `wr_fifo_depth` | 有 | **无** |
| 额外 | 重新枚举 + `sdw_handle_slave_status` | `sdw_bus_exit_clk_stop`（0 传输） |

**结论：分支 B 的语义是"假设硬件寄存器全都在"。一旦这个假设不成立，它恢复的是一个"总线时钟在跑、但 COMP 没使能 / FIFO 没配置"的残缺状态。** 而 `COMP_CFG.ENABLE = 0` 恰好能同时解释"帧发生器起不来"和"命令引擎不消费"两个现象——这就是 §5 的 H-D。

---

## §3 C2：写命令的完整生命周期

### 3.1 调用链（从 ASoC 到硬件）

```
sdw_transfer(bus, msg)                    bus.c:294
 └ do_transfer()                          bus.c:234   retry = bus->prop.err_threshold
    └ bus->ops->xfer_msg()                → qcom_swrm_xfer_msg()   qcom.c:973
       ├ READ : qcom_swrm_cmd_fifo_rd_cmd()   qcom.c:529   （每字节 1 条，QCOM_SWRM_MAX_RD_LEN=1）
       └ WRITE: qcom_swrm_cmd_fifo_wr_cmd()   qcom.c:481   （每字节 1 条）
          ├ swrm_wait_for_wr_fifo_avail()     qcom.c:429 ← 失败点，报 err write overflow
          ├ reg_write(CMD_FIFO_WR_CMD)        qcom.c:505   ← 真正入队
          ├ [广播] swrm_wait_for_wr_fifo_done()  qcom.c:511 （返回值丢弃）
          └ [广播] wait_for_completion(broadcast, 100ms)   ← 唯一有确认的路径
```

上游的三个调用者：

| 调用者 | 时机 | 每次都写吗 |
|---|---|---|
| `sdw_stream_add_master` / `sdw_enable_stream`（经 codec 的 hw_params/prepare） | capture 开流 | 是，很多条 |
| `sdw_bus_clk_stop()` 的广播（qcom.c:1791 → bus.c:1162） | **每次 runtime suspend** | 是，固定 1 条 |
| `sdw_bus_prep_clk_stop()` 的 `sdw_slave_clk_stop_prepare` | suspend | **本板不发**（`simple_clk_stop_capable = true` 直接跳过，bus.c:1089-1099） |

### 3.2 六个问题

**(1) 写 FIFO 前是否需要其他控制寄存器配置？**
需要，且不止一个：`COMP_CFG.ENABLE`（总开关）、`MCP_FRAME_CTRL`（帧结构）、`MCP_BUS_CTRL`（总线时钟）、`CMD_FIFO_CFG`（重试/继续执行）、`MCP_CFG.no_pings`、`ENUMERATOR_CFG`。**其中只有 `MCP_BUS_CTRL` 会在 resume 后被恢复**（§2.5）。

**(2) FIFO 消费是否依赖中断？**
**不依赖。** 命令由 MCP 命令引擎在帧边界自动取出发送；中断只用于**回报**（`SPECIAL_CMD_ID_FINISHED` 完成广播、`WR_CMD_FIFO_OVERFLOW`、`CMD_ERROR`）。所以"FIFO 不动"不等于"中断坏了"——反过来说，**中断坏了也不会让 FIFO 不动**。

**(3) 中断处理函数是否负责推进命令？**
不推进，但**负责唯一的恢复动作**：`WR_CMD_FIFO_OVERFLOW`（qcom.c:784-792）和 `CMD_ERROR`（qcom.c:793-801）都会 `reg_write(SWRM_CMD_FIFO_CMD, SWRM_CMD_FIFO_FLUSH)`，即**清空写 FIFO**。

⇒ **这是全系统唯一能解除"FIFO 锁死"的代码路径。** 而：
- 触发条件是硬件真的报了 overflow/CMD_ERROR；
- 我们的场景里软件根本没写（每次都自己拒绝），硬件不会产生 WR overflow；
- 若引擎已死，也不会产生 CMD_ERROR；
- **中断是 `IRQF_TRIGGER_RISING`（qcom.c:1629），而 DTS 写的是 `IRQ_TYPE_LEVEL_HIGH`（sm8250.dtsi:2724/2770），驱动用边沿覆盖了电平语义**；
- 状态位只在 handler 内 `INTERRUPT_CLEAR` 清（qcom.c:849），分支 B 的 resume **不清**除 clash 之外的任何位。

**⇒ 一旦某次边沿在"块被时钟门控 / 正在 resume"的窗口里被漏掉，状态位永久挂起，再没有新边沿，FLUSH 永不执行。** 这是一个自锁闭环，且分支 B 无法退出它。

**(4) 命令执行是否依赖 `MCP_BUS_CTRL` / 帧发生器？**
是。两者都依赖 `COMP_CFG.ENABLE`。`MCP_BUS_CTRL.BIT(1)` 由分支 B 恢复，**`COMP_CFG.ENABLE` 不恢复**。

**(5) 是否存在"驱动认为写成功、硬件其实没消费"？**
**存在，而且是默认行为。** 非广播写（qcom.c:523-525）：

```c
} else {
        ret = SDW_CMD_OK;      /* 注释原文："Its assumed that write is okay as we do not get any status back" */
}
```

普通写**零等待、零确认**。驱动对"命令是否被执行"完全没有反馈通道，唯一的间接信号就是"下一次 FIFO 满"。这意味着**我们看到的报错是迟到的、匿名的**，无法反推是哪一条命令丢了。

**(6) FIFO 恒等于深度，是否等于中断有问题？**
不等于，且恰好相反：中断坏了不会让 FIFO 停住；FIFO 停住只可能是引擎不消费或软件不敢写。

### 3.3 失败传播链（为什么一直没人报错）

```
reg_read(CMD_FIFO_STATUS) 连续 31 次 count >= depth
  → dev_err_ratelimited("err write overflow")            qcom.c:448   ← 唯一可见信号
  → return -EIO                                          qcom.c:449
  → qcom_swrm_cmd_fifo_wr_cmd() return SDW_CMD_FAIL_OTHER qcom.c:499
  → qcom_swrm_xfer_msg() return SDW_CMD_IGNORED           qcom.c:997
  → find_response_code() → -ENODATA                       bus.c:223-224
  → do_transfer(): ret == -ENODATA → 立即返回，不重试      bus.c:245
  → sdw_bus_clk_stop(): ret != 0 但 == -ENODATA → 不打印   bus.c:1165
  → swrm_runtime_suspend(): ret < 0 && ret != -ENODATA 为假
  → 继续 clk_disable_unprepare()，return 0                qcom.c:1798-1807
```

**实测印证**：`v74b-e1b.txt` / `v74a-dmesg.log` 里
- `trf on Slave ... failed`：**0 条**
- `ClockStopNow Broadcast msg failed`：**0 条**
- `bus clock stop failed` / `prepare clock stop failed`：**0 条**

即：全部失败都被 `-ENODATA` 白名单吃掉了，PM 核心认为 suspend 正常。**FIFO 里留着未消费的命令，时钟照样被关掉，没有人知道。**

---

## §4 C3：suspend / resume 逐项对照

| 项目 | suspend | resume（分支 B，本板） | 是否对称 |
|---|---|---|---|
| **iface 时钟**（= macro `*_CORE_MCLK`） | `clk_disable_unprepare`（qcom.c:1798） | `clk_prepare_enable`（qcom.c:1714，**返回值忽略**） | 对称（但失败无感知） |
| **SWRM 控制器启停** | 不 reset、不掉电 | 不 reset（`reset_control_reset(NULL)` 空操作） | "都不做"，靠硬件自留 |
| **CMD FIFO 配置**（0x314） | 不保存、不处理 | **不恢复** | ✗ 单向缺失 |
| **帧发生器** | 通过广播 `CLK_STP_NOW` 停 | 只重启总线时钟（`MCP_BUS_CTRL.BIT(1)`），**不重写 `COMP_CFG.ENABLE` / `MCP_FRAME_CTRL`** | ✗ 单向缺失 |
| **中断状态** | 只 mask clash 位；不清 pending | 只 clear + unmask clash 位；**不清其他 pending** | 部分 |
| **控制器复位** | 无 | 无（分支 A 才有 `SWRM_COMP_SW_RESET`） | 都不做 |
| **FIFO 排空** | `swrm_wait_for_wr_fifo_done()`（15.5ms 上限，**返回值丢弃**） | 无 | ✗ suspend 可以在未排空时继续 |
| **`wr_fifo_depth`** | — | **不重读** | ✗ |
| **slave 枚举** | `sdw_bus_prep_clk_stop`（本板空转） | `sdw_bus_exit_clk_stop`（本板 0 传输） | 都是空转 |

### 哪些寄存器"必然保留"、哪些"可能被清"

| 类别 | 判断 | 依据 |
|---|---|---|
| 只要 LPASS 电源域不掉 | **全部保留** | suspend 无 reset / 无掉电 |
| 若 LPASS 电源域塌陷 | **全部回到复位值**（`COMP_CFG=0`、`CMD_FIFO_CFG=0`、`MCP_FRAME_CTRL=0`、`ENUMERATOR_CFG=0`） | 无 PD 句柄、无恢复代码 |
| 必然丢失 | **FIFO 内的待执行命令** | 时钟停了就不推进；复位/掉电清 FIFO |
| 必然保留（软件侧） | `ctrl->wr_fifo_depth`（内存变量） | 不重读 → **即使硬件恢复了，软件仍用旧值** |

---

## §5 假设排序（按证据强度，不预设答案）

### 5.1 排序表

| 排名 | 假设 | 支持证据 | 反对证据 | 强度 |
|---|---|---|---|---|
| **H-1** | **resume 分支 B 的恢复不完整，是该平台上 FIFO/帧发生器的结构性缺陷** | §2.5 逐项对照：init 13 步只恢复 1 步；`COMP_CFG.ENABLE` 与 `CMD_FIFO_CFG` 从不重写；分支 A 与分支 B 能力差异巨大；两个 master 都出问题 | probe 时同一段代码是好的 → 说明只有"硬件状态真丢了"才暴露，而这一点未证实 | **高（结构性事实）** |
| **H-2** | **报错来自 suspend 的广播写**（机制成立，但**附条件**） | §5.2 时间戳：13 条中 8 条按 3.3–4.6s 间隔出现；源码 `swrm_runtime_suspend → sdw_bus_clk_stop → sdw_bwrite_no_pm(BROADCAST, CLK_STP_NOW)`（`bus.c:1162`）**每次 suspend 必发一条** | **修正**：E3-A 的 12 次 autosuspend 零 overflow **不构成反证** —— `swrm_wait_for_wr_fifo_avail` 检查"有无空位"而非"能否排空"，深度 16、12 轮 ≤12 条，不会触发。真实条件是 **FIFO 已被前序失败操作塞满**（`docs/v74d-resume-clk-chain-audit.md` §5.1） | **高（附条件）** |
| **H-3** | **FIFO 已经"锁死"且分支 B 无法自愈** | 唯一 FLUSH 在中断里（§3.2(3)）；边沿触发 + 只在 handler 清位；分支 B 不 reset；`count==depth` 后软件永不再写 | 未实测 count 是否真的停在 depth | **中高（逻辑闭环，缺一个读数）** |
| **H-4** | **`wr_fifo_depth == 0`（COMP_PARAMS[14:10] 读出 0）** | 判据 `count==depth` 对 `0==0` 成立，能 100% 复现"每次都报、永远不排空"；深度值只在 init 末尾读一次。**E1.5 后升级为最高**：棘轮模型要求 `depth ≤ 1` 才能解释"第一次开流就报错"，而 1 条深度的 FIFO 不合理（见 `docs/v74c-e1v5-runtime-pm-isolation.md` §3 推论 3） | **原反对证据已撤回**：曾以"probe 期若有 SDW 访问就会报错"反对，但 `wcd938x_sdw_probe()` 无任何 regmap 访问、TX 侧 regmap 起始为 cache-only、枚举靠硬件状态寄存器 —— "1601 前无 SDW 传输"只是假设，不是事实 | **高（1 个寄存器即可结案）** |
| **H-5** | **`COMP_CFG.ENABLE` 在 resume 后为 0（电源域塌陷或 COMP_CFG 丢失）** | 唯一能**同时**解释"帧发生器起不来"和"命令不消费"的单点故障；resume 确实不写它 | swr2 的帧同步检查**有时通过**（1601/1604/1609/1612 那几次没有 swr2 的 `link failed`），若 ENABLE 恒为 0 不可能通过 | **中** |
| **H-6** | **FIFO 计数读回不可信（未上电 → 0xFFFFFFFF，或位域错位）** | 若读出全 1，`count=31 >= depth` 恒成立 | 已基本排除：probe 时 `COMP_PARAMS` 端口数读出 5+1/6/1 的合理值；swr1 帧同步判**失败**说明读到的 `COMP_STATUS` bit0=0，不是全 1 | **低（接近排除）** |
| **H-7** | LINK_MANAGER EE 归属错误 | — | v1.5.1 上 init 与 resume **都不写** `LINK_MANAGER_EE`（只有 1.7.0 和 ≥2.0 写），两者一致，不构成差异 | **排除** |
| **H-8** | USB/EE 换主、硬件版本不同 | `COMP_PARAMS` 端口数比主线 sm8250-mtp 每个方向都多 1（见 §5.3） | 端口数差异不影响 FIFO 深度字段 | **低（但提示不能假定深度=8）** |

### 5.2 日志时间戳证据（H-2）

`v74b-e1b.txt` 中 `3230000.soundwire` 的 13 条 `err write overflow`，簇内间隔：

```
1601.080662
1604.507195  +3.427s
1609.148422  +4.641s
1612.483045  +3.335s
1720.416299  +107.933s   ← 簇间（人工轮次）
1724.301216  +3.885s
3133.934314  +1409.633s  ← 簇间
3137.636372  +3.702s
3292.549613  +154.913s   ← 簇间
3296.676515  +4.127s
3300.530237  +3.854s
3411.333226  +110.803s   ← 簇间
3414.996594  +3.663s
```

簇内间隔 3.3–4.6s，均值 ≈ 3.9s；`pm_runtime_set_autosuspend_delay(dev, 3000)`（qcom.c:1674）。**13 条里有 8 条严格落在"+3.3~4.6s"这个位置上**，即出现在上一次操作之后的第一个 autosuspend 周期。剩下 5 条是各簇的第一条，与人工轮次的 open 时刻重合，**无法排除是开流写**。

所以准确的结论是：**≥8/13 可以确定来自 suspend 的广播写；≤5/13 可能来自 capture 写路径。** 单凭日志无法进一步切分——这正是 §6 的 E1.5 要解决的。

同时注意 `1720.361` 的时序：
```
1720.361401  3230000: link status not disconnected     ← 分支 B 帧同步失败
1720.387878  3230000: link failed to connect
1720.416299  3230000: err write overflow                ← 29ms 之后，不是 resume 内部
```
**报错在 `link failed to connect` 之后 29ms**（约 2 条 printk 的串口时间），说明它是 resume 返回之后的下一次操作，不是 resume 的一部分。这与 S2（resume 零传输）吻合。而 1601 那一簇顺序相反（overflow 在 1601.080，swr1 帧同步失败到 1601.135 才出现），说明**两种先后顺序都真实存在**，进一步说明"帧发生器失败"与"FIFO 报错"之间没有固定因果。

### 5.3 附带发现：COMP_PARAMS 端口数与 DTS 不一致

```
[1.034848] 3210000: din-ports  (0) mismatch with controller (1)
[1.035112] 3210000: dout-ports (5) mismatch with controller (6)
[1.037974] 3230000: din-ports  (5) mismatch with controller (6)
[1.038011] 3230000: dout-ports (0) mismatch with controller (1)
```

硬件在**每个方向上都比主线 sm8250-mtp 的假设多 1 个端口**。DTS 值会覆盖硬件值（qcom.c:1427-1445），所以：
- `pconfig` 只分配 5 个（+1 个占位），第 6 个端口不可能被使用；
- 反方向的 1 个端口也永远用不上；
- **这不是当前 FIFO 故障的原因**，但它证明这块 IP 的 `COMP_PARAMS` 与主线假设存在系统性偏移 —— 因此 `wr_fifo_depth = COMP_PARAMS[14:10]` 的值**必须实测，不能假定是 8**。

---

## §6 最小观测点（不碰会主动唤醒设备的接口）

### 6.1 排除掉的观测手段

| 手段 | 为什么不能用 |
|---|---|
| `/sys/kernel/debug/clk/*/clk_summary` | `clk_summary_show()` 先 `clk_pm_runtime_get_all()`（clk.c:3336），会唤醒全部三个 macro（v74-B/E1 已实证） |
| `/sys/kernel/debug/qualcomm-sdw/qualcomm-registers` | `swrm_reg_show()` 直接 `pm_runtime_get_sync()`（qcom.c:1511），且是全寄存器 dump |
| 任何 debugfs 读寄存器 | 同上 |
| `dmesg` 里的 `err write overflow` 计数 | 口径错（H-2），不能当"开流失败次数" |

### 6.2 建议的唯一实验：E1.5（把"唯一命令源"关掉）

**原理**：`swrm_runtime_suspend()` 是唯一"每次必发一条命令"的路径。把 runtime PM 钉在 active，就**从系统里删掉了这个命令源**，且不碰任何寄存器、不改内核、可完全回退。

```sh
# 1) 钉住 active（驱动不再 suspend，也就不再发 CLK_STP_NOW 广播）
echo on > /sys/devices/platform/soc@0/3230000.soundwire/power/control
cat /sys/devices/platform/soc@0/3230000.soundwire/power/runtime_status   # 期望 active

# 2) 复验 capture（同一二进制、同一命令）
./pcmcap cap 1

# 3) 期间观察 dmesg 是否还出现 err write overflow
dmesg | tail -20

# 4) 复位
echo auto > /sys/devices/platform/soc@0/3230000.soundwire/power/control
```

**预测矩阵（三种结局互斥，每种都直接否掉一半假设）：**

| 结局 | 含义 | 后续 |
|---|---|---|
| **A. overflow 完全消失，`hw_params` 仍 -22** | H-2 成立：这些报错**全部**来自 suspend；FIFO 从未被真实写满过；capture 的 -22 是**另一个独立故障**（AFE/DPCM 参数层面，不在 SoundWire 写路径） | 立刻转向 -22 的精确定位（E4），FIFO 线暂时关闭 |
| **B. overflow 消失，`hw_params` 变成功** | 故障就在 suspend/resume 对 FIFO 的破坏（H-1+H-3），且"H-4 depth==0"被否掉 | 最小修法方向明确：分支 B 补 `COMP_CFG` + `CMD_FIFO_CFG`，或对 SWRM 类设备强制走分支 A |
| **C. overflow 仍在，且出现在 open/hw_params 时刻** | 写路径确实撞上 `count == depth`，FIFO 有 ≥depth 条从未被消费的命令，**引擎停摆成立**（H-4 被否，"软件不敢写"被否） | 进 E2 读寄存器，确认 `depth` 与 `count` 的具体值 |

**这个实验的价值在于：它用"删掉一个命令源"来替代"读寄存器"，全程不唤醒、不写硬件、单变量、可秒回退。**

### 6.3 如果必须读寄存器（E2，需单独授权）

只有结局 C 才需要，且只需 **2 个寄存器**：

| 地址 | 寄存器 | 判据 |
|---|---|---|
| `0x100` | `COMP_PARAMS` | `[14:10]` → `wr_fifo_depth`。**若为 0，直接结案（H-4）** |
| `0x30C` | `CMD_FIFO_STATUS` | `[12:8]` → 当前 `count`；`[20:16]` → 读 FIFO 计数 |

判定表：

| `depth` | `count` | 结论 |
|---|---|---|
| 0 | 0 | **H-4 成立**：驱动从未写入，硬件无辜 |
| N>0 | N | 真满：引擎不消费（H-3 / H-5） |
| N>0 | <N | 与日志矛盾 → 说明读到的不是同一时刻的状态，需重测 |
| 0x1F / 0xFFFFFFFF | 任意 | 寄存器不可信（H-6），回到电源域问题 |

采样时点建议三个：`power/control=on` 后立即、一次失败的 `open` 后立即、一次失败的 suspend 后立即。**注意 E2 会 `pm_runtime_get_sync` 改变现场，必须与 E1.5 分开做。**

### 6.4 明确不做

- 不把 `qcom_swrm_init()` 塞进 resume（会在运行中触发 §1.1 ⑧⑨⑫ 的 `COMP_CFG` 使能抖动，可能引入新问题）
- 不给 SWRM 加 `pm_runtime_get_sync`
- 不改 `SWR_OVERFLOW_RETRY_COUNT` 超时
- 不同时改两个 master
- 不动 DTS 的 `qcom,din-ports` / `qcom,dout-ports`（§5.3 的问题是独立的，不该混进来）
- 暂不读 `qualcomm-registers`

---

## §7 结论表（填 v74-B 那张表）

| 结论 | 状态 | 依据 |
|---|---|---|
| RX Macro cache-only 是帧同步失败根因 | **✗ 已退出主线** | E1：`pm_runtime_enable` 早于 `register_mclk_output`，`clk_core_prepare` 先 `clk_pm_runtime_get` |
| `clk_summary` 会干扰 runtime PM 观测 | **✓ 已确认** | clk.c:3336 / 3310 / 207 |
| TX MCLK / AFE 投票完全缺失 | **✗ 已排除** | TX_CORE_MCLK 4→6、NPL 2→4、HW_MACRO/DCODEC 3→4 |
| TX 帧发生器失败是 FIFO 阻塞的必要条件 | **✗ 不成立** | 两者时间上可先可后（1601 vs 1720 两种顺序都出现过）；分支 B 的帧同步失败只打印不阻断 |
| TX FIFO 始终无法排空 | **△ 口径需改** | 是"软件在写之前就放弃"，不是"写进去没被消费"；`err write overflow` 在 `reg_write` 之前 |
| FIFO 初始化状态异常 | **△ 候选** | `wr_fifo_depth==0`（H-4）或 `COMP_CFG`/`CMD_FIFO_CFG` 未恢复（H-1），同一组读数可判定 |
| 硬件命令执行引擎没有消费命令 | **△ 候选** | 与上一条互斥，取决于 `count` 是否恒等于 `depth` |
| runtime suspend 后配置丢失 | **△ 候选** | 分支 B 只恢复 1/8 初始化项（源码事实）；但本平台无 PD 引用，"是否真掉电"未验证 |

**一句话**：问题已经从"RX Macro 时钟"正确地移到了"SWRM 命令通道"，但下一步不该直接修 resume，而应该先用 **E1.5 把 suspend 这个命令源摘掉**，看一眼报错会不会整体消失——这一步能一刀切开"FIFO 真满"和"软件没写"两种完全不同的世界，而代价是 3 行 sysfs 命令和 1 次可回退的重跑。

---

## §8 附：证据索引

| 内容 | 位置 |
|---|---|
| `swrm_wait_for_wr_fifo_avail` | `drivers/soundwire/qcom.c:429-453` |
| `swrm_wait_for_wr_fifo_done` | `qcom.c:455-479` |
| `qcom_swrm_cmd_fifo_wr_cmd` | `qcom.c:481-527` |
| `qcom_swrm_cmd_fifo_rd_cmd`（也调 `wait_wr_fifo_avail` 且返回值忽略） | `qcom.c:529-580`（调用点 :541） |
| `swrm_wait_for_frame_gen_enabled` | `qcom.c:860-878` |
| `qcom_swrm_init` | `qcom.c:880-959` |
| FIFO FLUSH 中断恢复 | `qcom.c:784-801` |
| `IRQF_TRIGGER_RISING` | `qcom.c:1627-1631` |
| `hclk = devm_clk_get(dev, "iface")` | `qcom.c:1585` |
| probe 里调 `qcom_swrm_init` | `qcom.c:1663` |
| autosuspend 3000ms | `qcom.c:1674` |
| `swrm_runtime_resume` | `qcom.c:1704-1767` |
| `swrm_runtime_suspend` | `qcom.c:1769-1808` |
| `sdw_bus_prep_clk_stop` / `clk_stop` / `exit_clk_stop` | `drivers/soundwire/bus.c:1054 / 1154 / 1183` |
| `SDW_CMD_IGNORED → -ENODATA` | `bus.c:223-224` |
| `simple_clk_stop_capable = true` | `sound/soc/codecs/wcd938x-sdw.c:1188` |
| swr 节点（v1.5.1 / iface=macro mclk / 无 power-domains） | `arch/arm64/boot/dts/qcom/sm8250.dtsi:2720-2744, 2767-2792` |
| slave 节点无 `mipi-sdw-clock-stop-mode1` | `dts/sm8250-huawei-mrr-w29-common.dtsi:1219-1237` |
| 端口数 mismatch 实测 | `logs/v73b-dmesg.log:538-541`、`logs/v74a-dmesg.log:538-541` |
| overflow 时间戳序列 | `logs/v74b-e1b.txt:203-296` |
