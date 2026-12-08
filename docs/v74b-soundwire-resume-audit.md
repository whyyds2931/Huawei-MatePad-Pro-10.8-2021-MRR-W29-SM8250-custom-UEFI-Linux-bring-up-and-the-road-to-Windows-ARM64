# v74-B SoundWire Runtime Resume 故障源码审计

- 日期：2026-11-16
- 设备：Huawei MatePad Pro 10.8 2021（MRR-W29 / SM8250-AC）
- 当前运行版本：v73b（未改动）
- 本轮性质：**只读审计**。未修改 DTS/驱动，未构建，未刷机，未对设备执行任何写操作
- 证据等级标注：`[源码]` 内核源码原文 / `[设备]` 实机日志或 sysfs 实测 / `[推测]` 由上述两者推断，未直接观测

---

## 0. 结论摘要

1. **3230000（TX/swr2）与 3210000（RX/swr1）的故障不是同一件事**，必须分开处理：
   - 3210000：`swrm_wait_for_frame_gen_enabled()` 判 `SWRM_FRM_GEN_ENABLED` 未置位 → 帧同步根本没跑起来 → `link failed to connect`。
   - 3230000：从**未**报帧同步失败，只在写命令 FIFO 时 `err write overflow`。即"帧同步认为已使能，但命令发不出去"。
2. RX master 被拖进来不是因为它参与了 capture：它**不在本卡的任何 DAI Link 里**（`[设备]` 卡 debugfs 无 `3210000.soundwire` 目录；`/proc/asound/pcm` 无 playback BE）。它被唤醒只可能来自"对该总线上 slave 的寄存器访问"或"对 master 自身的 `pm_runtime_get_sync`"，后者只有 `qcom_swrm_startup()` 与 debugfs 两处。
3. 最可能的 RX 侧根因（**证据强度：中高**）：`rxmacro`（3200000）未被 runtime resume，但它作为 swr1 的 `iface` 时钟提供者，其 `clk_ops.enable` 仍被时钟框架调用；该回调写入的寄存器落在 **cache-only 的 regmap** 上，硬件 `CDC_RX_CLK_RST_CTRL_SWR_CONTROL` 的 SWR 时钟使能位从未真正置位。
4. TX 侧（swr2）的 FIFO overflow **不能用"链路没起来"解释**，因为它的帧同步检查通过了。候选解释见 §10 的 H2/H3，两者都有源码依据但都缺一条现场证据。
5. `hw_params = -22` 的具体返回点**本轮未能定位**。已把范围压到"静默返回 -EINVAL 的少数几处"，并给出下一轮的决定性实验（§11）。这一条必须如实标注为未解决，不允许用猜测填补。
6. DTS 资源侧**未发现任何差异**：`&swr1` / `&swr2` 两个节点与主线 `sm8250-mtp.dts` 逐字符相同（仅行尾符差异）。

---

## 1. FIFO overflow 调用链（逐行）

### 1.1 三个相关函数的真实位置

| 函数 | 位置 |
|---|---|
| `swrm_wait_for_wr_fifo_avail()` | `drivers/soundwire/qcom.c:429` |
| `swrm_wait_for_wr_fifo_done()` | `drivers/soundwire/qcom.c:455` |
| `swrm_wait_for_frame_gen_enabled()` | `drivers/soundwire/qcom.c:860` |
| `qcom_swrm_cmd_fifo_wr_cmd()` | `drivers/soundwire/qcom.c:481` |
| `qcom_swrm_cmd_fifo_rd_cmd()` | `drivers/soundwire/qcom.c:529` |
| `qcom_swrm_init()` | `drivers/soundwire/qcom.c:880` |
| `swrm_runtime_resume()` | `drivers/soundwire/qcom.c:1704` |
| `swrm_runtime_suspend()` | `drivers/soundwire/qcom.c:1769` |

### 1.2 FIFO 可用性判断（`[源码]` qcom.c:429-453）

```c
static int swrm_wait_for_wr_fifo_avail(struct qcom_swrm_ctrl *ctrl)
{
	u32 fifo_outstanding_cmds, value;
	int fifo_retry_count = SWR_OVERFLOW_RETRY_COUNT;      /* = 30，qcom.c:144 */

	do {
		ctrl->reg_read(ctrl, ctrl->reg_layout[SWRM_REG_CMD_FIFO_STATUS], &value);
		fifo_outstanding_cmds = FIELD_GET(SWRM_WR_CMD_FIFO_CNT_MASK, value);

		if (fifo_outstanding_cmds < ctrl->wr_fifo_depth)
			return 0;

		usleep_range(500, 510);
	} while (fifo_retry_count--);

	if (fifo_outstanding_cmds == ctrl->wr_fifo_depth) {
		dev_err_ratelimited(ctrl->dev, "%s err write overflow\n", __func__);
		return -EIO;
	}
	return 0;
}
```

要点：

- 判据是 `未完成的写命令数 < wr_fifo_depth`，即"FIFO 里还有空位"。
- 轮询上限 30 次 × (500~510)µs ≈ **15.0~15.3ms**，超时才报错。日志中 4 次 overflow 都意味着"连续 15ms 一个命令都没被消费"。
- `wr_fifo_depth` 唯一赋值点在 `qcom_swrm_init()`（qcom.c:953-956），从 `SWRM_COMP_PARAMS` 读出，**只在 probe 与 `clock_stop_not_supported` 分支的 resume 里跑**。我们走的是另一分支，所以这个值从开机起就没再刷新过。
- 寄存器访问路径是 **MMIO** 而非 AHB bridge：`qcom_swrm_probe()` 只有在父设备是 slimbus 时才用 `qcom_swrm_ahb_reg_*`（qcom.c:1551-1564），SM8250 的 LPASS 主控走 `qcom_swrm_cpu_reg_read/write`（readl/writel）。

### 1.3 调用者是否忽略返回值（这是本轮的重点问题）

| 调用点 | 是否检查返回值 | 后果 | 证据 |
|---|---|---|---|
| `qcom_swrm_cmd_fifo_wr_cmd()` qcom.c:498 | **检查** | `return SDW_CMD_FAIL_OTHER`，**不会**再写 `CMD_FIFO_WR_CMD` | `[源码]` |
| `qcom_swrm_cmd_fifo_rd_cmd()` qcom.c:541 | **忽略** | 前一条注释写着"avoid overflow"，但返回值被丢弃，随后照常写 `CMD_FIFO_RD_CMD` | `[源码]` |
| `qcom_swrm_stream_alloc_ports()` qcom.c:1281-1285 | **忽略** | `sdw_stream_add_master()` 的返回值被丢弃，函数**恒定返回 0** | `[源码]` |
| `qcom_swrm_init()` qcom.c:949 | **忽略** | `swrm_wait_for_frame_gen_enabled()` 结果不参与返回值 | `[源码]` |
| `swrm_runtime_resume()` qcom.c:1713 | **忽略** | `clk_prepare_enable(ctrl->hclk)` 返回值丢弃 | `[源码]` |
| `swrm_runtime_resume()` qcom.c:1758 | **检查但只打印** | 帧同步失败只 `dev_err`，函数末尾仍 `return 0` | `[源码]` |
| `qcom_swrm_startup()` qcom.c:1341 | 检查（放行 -EACCES） | 失败会向上返回 | `[源码]` |

**这张表解释了一个关键现象**：`hw_params` 返回 -22 并不代表 SoundWire 段成功或失败——`qcom_swrm_hw_params()` 结构上不可能返回 -22（它只会返回 `qcom_swrm_stream_alloc_ports()` 的 -ENOMEM/-EBUSY，其余路径恒为 0）。所以 **-22 一定来自本链路上的其他 DAI 或 ASoC 核心**（§10 H4）。

### 1.4 帧同步判定（`[源码]` qcom.c:860-878）

```c
	do {
		ctrl->reg_read(ctrl, ctrl->reg_layout[SWRM_REG_FRAME_GEN_ENABLED], &comp_sts);
		if (comp_sts & SWRM_FRM_GEN_ENABLED)     /* BIT(0) */
			return true;
		usleep_range(500, 510);
	} while (retry--);                                /* SWRM_LINK_STATUS_RETRY_CNT = 100 */
	dev_err(ctrl->dev, "%s: link status not %s\n", __func__,
		comp_sts & SWRM_FRM_GEN_ENABLED ? "connected" : "disconnected");
	return false;
```

100 × 500µs ≈ **50.5ms**。日志中 swr2 overflow（1601.080662）到 swr1 帧同步报错（1601.135612）间隔 **54.95ms**，正好是一个完整帧同步超时窗口加上 FIFO 超时余量——这条时间关系把两个事件串在同一个 resume 周期里（§8）。

---

## 2. Runtime PM 恢复顺序（严格时序，不是函数名罗列）

### 2.1 open 阶段（真正拉起 master 的地方）

```
用户 open("/dev/snd/pcmC0D0c")
 └─ soc_pcm_open()
     ├─ pinctrl_pm_select_default_state(component->dev)   × 卡内每个 component   [soc-pcm.c:975]
     ├─ snd_soc_pcm_component_pm_runtime_get(rtd)                                   [soc-pcm.c:978]
     │    └─ for_each_rtd_components: pm_runtime_get_sync(component->dev)           [soc-component.c:1187-1201]
     │         ├─ audio-codec (wcd938x)  → runtime_resume
     │         ├─ 3230000.soundwire      → swrm_runtime_resume  ★
     │         ├─ 3220000.txmacro        → tx_macro_runtime_resume
     │         └─ q6afe / q6routing
     └─ DPCM: dpcm_fe_dai_startup → dpcm_be_dai_startup → __soc_pcm_open(be)
            └─ 同一套 component pm_runtime_get + snd_soc_dai_startup
                 └─ qcom_swrm_startup() → pm_runtime_get_sync(ctrl->dev)             [qcom.c:1337]
```

关键点：**这张卡里没有 `3200000.rxmacro`，也没有 `3210000.soundwire`**，所以上面这个 `for_each_rtd_components` 循环不会碰它们。`[设备]` 卡 debugfs 目录清单可证：

```
17300000...service@4:dais / service@7:dais / service@8:routing
3220000.txmacro / 3230000.soundwire / audio-codec / MultiMedia1-3 / dapm
```

（`/sys/kernel/debug/asoc/components` 是**全局**组件表，包含 `3210000.soundwire`、`3200000.rxmacro`、`3370000.codec`，不能用来判断卡片成员资格——这是 v74-A 之后容易踩的一个坑，先在此说明。）

### 2.2 `swrm_runtime_resume()` 的实际执行序列（`[源码]` qcom.c:1704-1767）

SM8250 两个 master 的 `compatible = "qcom,soundwire-v1.5.1"`，对应 `swrm_v1_5_data`（qcom.c:261-266）。该结构体**没有** `.sw_clk_gate_required`，因此：

- probe 时不会去取 `swr_audio_cgcr` 复位（qcom.c:1566-1573）→ `ctrl->audio_cgcr == NULL`；
- resume 里的 `reset_control_reset(NULL)` 是空操作。

`clock_stop_not_supported` 初值 false，只在枚举中断里当某个 slave 声明 `clk_stop_mode1` 时置 true（qcom.c:674）。实机日志每轮只出现 **2 条** swr1 报错（"link status not ..." + "link failed to connect"），而 `if` 分支会因为 `qcom_swrm_init()` 内部再调一次帧同步检查而打出 **3 条**。据此判定：**走的是 `else` 分支**（`[设备]`+`[源码]` 交叉验证）。

`else` 分支逐步：

| # | 动作 | 源码位置 | 返回值处理 |
|---|---|---|---|
| 1 | `disable_irq_nosync(wake_irq)` | 1710-1713 | — |
| 2 | `clk_prepare_enable(ctrl->hclk)` | 1715 | **丢弃** |
| 3 | `reset_control_reset(audio_cgcr)` | 1733 | 空操作（NULL） |
| 4 | `reg_write(SWRM_MCP_BUS_CTRL, CLK_START)` | 1744 | — |
| 5 | `reg_write(INTERRUPT_CLEAR, MASTER_CLASH_DET)` | 1746-1747 | — |
| 6 | 掩码/使能中断 | 1749-1755 | — |
| 7 | `usleep_range(100,105)` | 1757 | — |
| 8 | `swrm_wait_for_frame_gen_enabled()` | 1758 | 失败仅 `dev_err` |
| 9 | `sdw_bus_exit_clk_stop()` | 1760-1762 | 失败仅 `dev_err` |
| 10 | `return 0` | 1767 | **恒定成功** |

**注意第 3、4 步之间缺了什么**：`qcom_swrm_init()` 里的 `SWRM_MCP_FRAME_CTRL_BANK(0)`（行/列）、`SWRM_ENUMERATOR_CFG`、`SWRM_MCP_CFG`（no-pings）、`SWRM_CMD_FIFO_CFG`（重试次数）、`SWRM_COMP_CFG`（COMP enable）**全部不在 resume 路径里**。也就是说：resume 假定这些寄存器在 clock-stop 期间保持不变，只重新拉起总线时钟。这个假定是否成立，是 §10 H2 的核心。

### 2.3 suspend 侧（`[源码]` qcom.c:1769-1800）

```
swrm_wait_for_wr_fifo_done()                    ← 返回值忽略
 → sdw_bus_prep_clk_stop()                       （-ENODATA 放行）
 → sdw_bus_clk_stop()
 → clk_disable_unprepare(ctrl->hclk)             ← 这里关掉 txmacro/rxmacro 提供给 SWR 的 iface 时钟
 → usleep 300us
 → enable_irq(wake_irq)
```

`pm_runtime_set_autosuspend_delay(dev, 3000)`（qcom.c:1676）→ 空闲 3s 后自动 suspend。这条与 §8 的 3.4s 间隔吻合。

---

## 3. 时钟与电源依赖（四层必须分开看）

用户要求区分"源码请求 enable / 时钟框架实际 enable / 寄存器是否可访问 / 硬件时钟是否真正运行"。逐层：

### 第 1 层：源码请求 enable

`swr1` 的 `clk` 是 `<&rxmacro>`，`swr2` 的是 `<&txmacro>`（`[源码]` sm8250.dtsi:2725、2776 附近）。resume 里唯一的时钟动作是 `clk_prepare_enable(ctrl->hclk)`，**返回值被丢弃**。

### 第 2 层：时钟框架实际 enable —— 这是关键分叉点

这些 master 的 `hclk` 不是普通 gate，而是 macro 驱动注册出来的 `swclk_gate_ops`（`[源码]` lpass-rx-macro.c:3716-3722）。

**rxmacro 的 enable 实现**（lpass-rx-macro.c:3669-3687）：

```c
static int swclk_gate_enable(struct clk_hw *hw)
{
	struct rx_macro *rx = to_rx_macro(hw);
	ret = clk_prepare_enable(rx->mclk);
	if (ret) { dev_err(...); return ret; }

	rx_macro_mclk_enable(rx, true);                                  /* regmap 写 */

	regmap_update_bits(rx->regmap, CDC_RX_CLK_RST_CTRL_SWR_CONTROL,
			   CDC_RX_SWR_CLK_EN_MASK, 1);                    /* regmap 写 */
	return 0;                      /* regmap_update_bits 的返回值被丢弃 */
}
```

**这个回调里没有任何 `pm_runtime_get_sync(rx->dev)`。**

**rxmacro 的 runtime_suspend**（lpass-rx-macro.c:3969-3981）：

```c
	regcache_cache_only(rx->regmap, true);
	regcache_mark_dirty(rx->regmap);
	clk_disable_unprepare(rx->fsgen / npl / mclk);
```

`rx_regmap_config.cache_type = REGCACHE_FLAT`（lpass-rx-macro.c:1670-1675）。

于是可以推出（`[源码]` 推断，`[推测]` 层）：当 rxmacro 处于 suspended（cache-only）而 SWR 控制器去 enable `hclk` 时，上面两条 `regmap` 写**只进缓存，不落到硬件**。时钟框架的 enable 计数 +1，`clk_summary` 会显示已使能，`swclk_gate_is_enabled()` 也会因为读缓存而返回 1 —— **但硬件的 SWR 时钟使能位从未置位**。这正是用户提示的"不能用一个 clock enable 计数器证明所有硬件时钟正常"。

### 第 3 层：寄存器是否可访问

`swrm_wait_for_frame_gen_enabled()` 读 `SWRM_REG_FRAME_GEN_ENABLED` 得到"未使能"，说明 **MMIO 通道本身是通的**（能读回确定值，不是全 0xFF 或挂死）。所以不是总线/电源域问题，而是 SWR 块的时钟门控没打开。

### 第 4 层：硬件时钟是否真正运行

`SWRM_FRM_GEN_ENABLED` 位由硬件在帧发生器真正启动后置位。它保持 0 → 帧同步没跑 → 后续所有 slave 命令无意义。

### 对照：txmacro 为什么不一样

**txmacro 的 runtime_resume 显式把 SWR 拉起来**（`[源码]` lpass-tx-macro.c:2416-2450）：

```c
	clk_prepare_enable(tx->macro / dcodec / mclk / npl / fsgen);
	if (tx->data->flags & LPASS_MACRO_FLAG_RESET_SWR)
		regmap_update_bits(..., CDC_TX_CLK_RST_CTRL_SWR_CONTROL,
				   CDC_TX_SWR_RESET_MASK, CDC_TX_SWR_RESET_ENABLE);
	regmap_update_bits(..., CDC_TX_CLK_RST_CTRL_SWR_CONTROL,
			   CDC_TX_SWR_CLK_EN_MASK, CDC_TX_SWR_CLK_ENABLE);
	regcache_sync(tx->regmap);
```

**rxmacro 的 resume 没有这两个 SWR 动作**（lpass-rx-macro.c:3983-4012 只做 mclk/npl/fsgen + `regcache_cache_only(false)` + `regcache_sync`）。

再加上一条结构性差异：`txmacro` 在 `wcd-capture-dai-link` 的 codec 列表里（`<&txmacro 0>`），BE open 时会被 `snd_soc_pcm_component_pm_runtime_get()` 主动 resume；`rxmacro` 不在任何 link 里，**没人 resume 它**。

所以两个 master 的行为差异是**结构性的**，不是偶发。

---

## 4. TX / RX Master 对比

| 维度 | 3230000（swr2, TX） | 3210000（swr1, RX） |
|---|---|---|
| compatible / data | `qcom,soundwire-v1.5.1` / `swrm_v1_5_data` | 同左（**完全一致**） |
| `iface` 时钟 | `<&txmacro>` | `<&rxmacro>` |
| DT `din/dout-ports` | din 5 / dout 0 | din 0 / dout 5 |
| 是否在卡内 | **是**（`<&swr2 0>`） | **否** |
| 对应 macro 是否在卡内 | **是**（`<&txmacro 0>`） | **否** |
| BE open 时是否被 pm 拉起 | 是（两处：component pm + `qcom_swrm_startup`） | 否（无 link → 无 component pm；`qcom_swrm_startup` 不适用） |
| macro 的 resume 是否自带 SWR 使能 | **是**（RESET_SWR + SWR_CLK_EN + regcache_sync） | **否**（只有 `regcache_cache_only(false)` + `regcache_sync`） |
| 本轮实测 | 帧同步通过，命令 FIFO 15ms 不排空 → overflow ×4 | 帧同步 50.5ms 超时 → `link failed to connect` ×2 |

**"为什么只做 Capture，RX master 也报错"的答案**：
它报错不是被当作 capture 通路使用，而是**被某个对 swr1 上 slave 的寄存器访问顺手唤醒了**。把 master 从 suspended 拉起来的路径只有两类（`[源码]`）：

1. 直接对 master 设备：`qcom_swrm_startup()`（qcom.c:1337）和 debugfs `swrm_reg_show()`（qcom.c:1511）；
2. 对该总线上的 slave 做读写：`sdw_nread/nwrite` 里的 `pm_runtime_get_sync(&slave->dev)`（bus.c:612、643），slave 的父设备就是 master。

swr1 不在任何 link 里 → 排除第 1 类 → **只剩第 2 类**。也就是说，capture 过程中**确实有代码访问了 `wcd_rx`（`sdw:2:0:0217:010d:00:4`）这个 slave**。至于具体是哪一次访问，日志无法区分（`[推测]`）：可能是 codec 组件的 DAPM/寄存器回写，也可能是 `wcd938x` 内部对 `sdw_priv[AIF1_PB]` 的引用。

顺带记录一条相关源码事实：`wcd938x_bind()` 里对两个 slave 建了 PM 依赖（`[源码]` wcd938x.c:3355-3362）：

```c
	/* As TX is main CSR reg interface, which should not be suspended first.
	 * expicilty add the dependency link */
	if (!device_link_add(wcd938x->rxdev, wcd938x->txdev,
			     DL_FLAG_STATELESS | DL_FLAG_PM_RUNTIME))
```

方向是 `consumer=rxdev, supplier=txdev`：**rx 活跃时必须保证 tx 已 resume**，反过来不成立。所以这条 link 解释不了"tx 活跃导致 rx 被拉起"，只能解释"rx 一旦被访问，tx 会被连坐拉起"。codec 的 regmap 也确实绑在 tx slave 上（wcd938x.c:3386 `wcd938x->regmap = wcd938x->sdw_priv[AIF1_CAP]->regmap`）。

---

## 5. DTS 资源审计

### 5.1 审计方法

把 `&swr1` / `&swr2` 两个节点从 MRR 与主线 `sm8250-mtp.dts` 中各抽出来做规范化 `diff`。

### 5.2 结果：**内容完全一致**

```diff
--- sm8250-mtp.dts
+++ sm8250-huawei-mrr-w29-common.dtsi
（整块 18 行仅行尾符 CRLF/LF 不同，逐字符内容相同）
```

两边都是：

```dts
&swr1 {
	status = "okay";
	wcd_rx: wcd9380-rx@0,4 {
		compatible = "sdw20217010d00";
		reg = <0 4>;
		qcom,rx-port-mapping = <1 2 3 4 5>;
	};
};
&swr2 {
	status = "okay";
	wcd_tx: wcd9380-tx@0,3 {
		compatible = "sdw20217010d00";
		reg = <0 3>;
		qcom,tx-port-mapping = <2 3 4 5>;
	};
};
```

`clocks` / `clock-names` / `interrupts` / `reg` / `qcom,ports-*` 全部来自 `sm8250.dtsi`（2720-2790 行），MRR 没有覆盖；`resets`、`power-domains`、`interconnects`、`pinctrl` **在两个节点上都不存在**（对主线也是），与"v1_5_data 不要求 `swr_audio_cgcr`"自洽。

### 5.3 结论

**DTS 侧没有可归因的差异。** 这一条很关键：它把嫌疑从"我们的板级 DT 写错了"彻底排除，指向"这条主线上 RX 侧的运行时路径本身在 SM8250 上不完整/未被触发"。

### 5.4 顺带排除一个可疑点

启动时那两条 `din-ports (5) mismatch with controller (6)` / `dout-ports (0) mismatch with controller (1)` 来自 `qcom_swrm_get_port_config()`（qcom.c:1429-1443）的 `dev_err`，语义是"DT 声明的端口数比硬件能力少一个"。`sm8250.dtsi` 里就是 `din-ports = <5>` 而硬件报 6，**主线 MTP 同样如此**，属既定写法，与本故障无关。

另外核过 `pconfig[]` 的索引基准：分配是 `nports + 1`，写指针是 `pconfig[i + 1]`（qcom.c:1449-1457），且 `set_bit(0, &port_mask)` 显式屏蔽 0 号端口 —— **不存在 1-based 端口号越界**。这条假设已排除。

---

## 6. `hw_params` 的调用顺序（决定 -22 可能出在哪）

`[源码]` `__soc_pcm_hw_params()`（soc-pcm.c:1300-1400）：

```
1) soc_pcm_params_symmetry()        —— 链路参数对称性
2) snd_soc_link_hw_params()         —— 机器驱动 link->ops->hw_params
3) for_each_rtd_codec_dais()        —— 按 DTS 顺序逐个 codec DAI
     ① <&wcd938x 1>  → wcd938x_codec_hw_params → wcd938x_sdw_hw_params → sdw_stream_add_slave()
     ② <&swr2 0>     → qcom_swrm_hw_params → qcom_swrm_stream_alloc_ports → sdw_stream_add_master()
     ③ <&txmacro 0>  → tx_macro_hw_params
4) for_each_rtd_cpu_dais()          —— q6afe TX_CODEC_DMA_TX_3
```

已核对的两处"嫌疑"：

- **第 2 步不可能是 -22**：`mrr_kona_snd_hw_params()` 只在 `cpu_dai->id` 落在 `PRIMARY_TDM_RX_0 ... QUINARY_TDM_TX_7` 时才调 TDM 参数；`TX_CODEC_DMA_TX_3 = 120` 不在该枚举范围，直接 `return 0`（`[源码]` mrr-kona.c:63-73）。
- **第 3① 步的 `sdw_config_stream()` 不是 -22**：它的两个 `-EINVAL` 分支都会 `dev_err`（"rate not matching" / "bps not matching"，stream.c），而设备上并没有这些日志。

`dpcm_be_dai_hw_params()` 的 unwind 分支有一条现成的 `dev_dbg`（soc-pcm.c:2247）：

```c
	dev_dbg(fe->dev, "ASoC: %s() failed at %s (%d)\n", __func__, be->dai_link->name, ret);
```

它**能直接点名是哪个 BE 失败**——但 `dev_dbg` 默认不输出。这是 §11 里最省事的一个抓手。

---

## 7. 已证实事实（按证据强度排列）

| 编号 | 事实 | 证据 |
|---|---|---|
| F1 | 两个 master 的 `compatible`、`data`、DT 资源完全一致，故障模式却不同：swr2 只报 FIFO overflow，swr1 只报帧同步失败 | `[源码]`+`[设备]` |
| F2 | swr1 / rxmacro **不属于本卡**；swr2 / txmacro 属于 | `[设备]` 卡 debugfs 目录 + `/proc/asound/pcm` 3 条 FE |
| F3 | resume 走 `else` 分支（clock-stop 可用），不重跑 `qcom_swrm_init()` | `[源码]`+`[设备]`（每轮恰 2 条报错而非 3 条） |
| F4 | `swrm_runtime_resume()` 无论链路是否起来都 `return 0`；`clk_prepare_enable` 返回值被丢弃 | `[源码]` |
| F5 | `qcom_swrm_hw_params()` 结构上不可能返回 -22 | `[源码]` `qcom_swrm_stream_alloc_ports()` 恒返 0 |
| F6 | rxmacro 的 `swclk_gate_enable()` 无 `pm_runtime_get_sync`，且其 regmap 在 suspend 后是 cache-only | `[源码]` |
| F7 | txmacro 的 `runtime_resume` 会做 SWR reset + SWR_CLK_EN，rxmacro 的不会 | `[源码]` |
| F8 | 两个 slave 当前 `status = UNATTACHED`、`runtime_status = suspended` | `[设备]` v74-A 现场记录 |
| F9 | 4 次 FIFO 超时的间隔约 3.3~4.6s，与 `autosuspend_delay = 3000ms` 同量级 | `[设备]`+`[源码]` |
| F10 | `sdw_bus_exit_clk_stop()` 会跳过非 ATTACHED 的 slave，无 slave 时直接 return 0，**不产生 FIFO 写** | `[源码]` |
| F11 | DTS 侧与主线 MTP 无差异 | `[源码]` diff |

---

## 8. 日志时间线（v74-A 现场，1601~1612s）

v74-A 的测试动作按序是：`set 0 → probe`（open 失败）、`set 1 → probe`（open 成功）、`cap 1`（hw_params -22），以及一次 `set 0 → probe → set 1 → probe` 的因果反证。

| 时刻 | 事件 | 归属 |
|---|---|---|
| 1601.080662 | `3230000: swrm_wait_for_wr_fifo_avail err write overflow` | TX master |
| 1601.135612 | `3210000: swrm_wait_for_frame_gen_enabled: link status not disconnected` | RX master，帧同步 50.5ms 超时结束 |
| 1601.147662 | `3210000: link failed to connect` | RX master，同一函数内紧随其后 |
| 1604.507195 | `3230000: ... err write overflow` | TX master |
| 1609.148422 | `3230000: ... err write overflow` | TX master |
| 1609.225194 | `3210000: ... link status not disconnected` | RX master |
| 1609.250453 | `3210000: link failed to connect` | RX master |
| 1612.483045 | `3230000: ... err write overflow` | TX master |

判读（`[推测]`，标注理由）：

- 1601.080 → 1601.135 的 **54.95ms** 与"FIFO 超时 15ms + 帧同步超时 50.5ms"重叠，说明这两条属于**同一个 resume 周期内的先后两段**：swr2 先写失败，紧接着 swr1 被（某个 slave 访问）唤醒并超时。
- 1601.135 → 1601.147 的 **12.0ms** 是串口控制台同步输出造成的排空延迟（两行 `dev_err` 背靠背，第一行阻塞在串口上），不代表有第二个调用。
- 每组之间 3.4s / 4.6s / 3.3s 的间隔与 `autosuspend_delay = 3000ms` 同量级（F9），说明**每一组都是一次独立的 suspend→resume 循环**，不是一次失败后的连续重试。
- 仅有 4 次 TX overflow 却只有 2 次 RX 帧同步失败：RX 的唤醒依赖"是否发生了对 rx slave 的访问"，不是每次 resume 都触发（`[推测]`，符合"RX 不在链路里"的结构事实）。

**未观察到**（这一点同样重要）：

- 没有 `bus failed to exit clock stop`（对应 F10：`exit_clk_stop` 因无 ATTACHED slave 直接返回）；
- 没有 `PM: ... failed` / `pm_runtime_get_sync failed`；
- 没有 `Failed to add route`、没有 `ASoC:` 新增消息、没有 codec 侧 `mbhc`/watchdog 报错；
- 没有 `Routing not setup` / `stream reg failed`（ADM 侧无异常）。

---

## 9. 候选根因（按证据强度排序，不预设立场）

### H1（证据强）RX master 的 iface 时钟"名义使能、实际未开"

**链路**：
`swr1 resume` → `clk_prepare_enable(<&rxmacro>)` → `swclk_gate_enable(rx)`（lpass-rx-macro.c:3669）→ `regmap_update_bits(CDC_RX_CLK_RST_CTRL_SWR_CONTROL, SWR_CLK_EN, 1)` → **regmap 处于 cache-only（suspend 时置位，rx-macro.c:3973）** → 写只进缓存 → 硬件 SWR 时钟门未开 → `SWRM_FRM_GEN_ENABLED` 恒 0 → 帧同步 50.5ms 超时 → `link failed to connect`。

**支持证据**：F2（rxmacro 不在卡内，无人 resume）、F6、F7、F10。
**反证/待验**：如果 `rxmacro` 实际一直是 active（从未 autosuspend），此假设不成立。
**判别实验**：见 §11-E1（一条只读命令即可判定）。

### H2（证据中）resume 不重跑 `qcom_swrm_init()`，SWR 块的配置寄存器未恢复

**链路**：clock-stop 期间 `clk_disable_unprepare(hclk)` 关掉 iface 时钟（qcom.c:1793），SWR 块可能因此丢失寄存器状态；resume 只补 `MCP_BUS_CTRL`（1744），不补 `MCP_FRAME_CTRL` / `ENUMERATOR_CFG` / `MCP_CFG` / `CMD_FIFO_CFG` / `COMP_CFG`。若 `CMD_FIFO_CFG` 的重试配置丢失或 `COMP` 未使能，命令处理引擎可能处于"能读到 FRM_GEN 已置位、但不消费 FIFO"的半瘫状态 —— 正好对应 swr2 的现象（帧同步通过、FIFO 不排空）。

**支持证据**：F3、F4；swr2 的帧同步确实通过（说明部分寄存器仍然有效），而 FIFO 完全不排空（说明命令通路异常）。
**反证/待验**：主线 MTP 用同一份代码工作正常，说明"不重跑 init"在正常情况下是可接受的 —— 因此本假设若要成立，必须叠加一个"本板 suspend 期间状态确实丢失"的额外条件。
**判别实验**：E2（唤醒后读 SWR 块寄存器快照，与 init 后快照对比）。

### H3（证据中）目标 slave 未 ATTACHED，命令被硬件重试占满 FIFO

**链路**：两个 slave 均 `UNATTACHED`（F8）。对未挂载设备发命令时，硬件按 `CMD_FIFO_CFG` 的重试次数反复尝试，单条命令长时间占用 FIFO；后续写入找不到空位 → 15ms 超时 → overflow。

**支持证据**：F8；`qcom_swrm_xfer_msg` 的写命令路径确实会等待 FIFO 空位。
**补充机制**：`sdw_transport_params()` / `sdw_slave_port_config()` 内部用的是 **`sdw_write_no_pm()` 系列**——它们**不取 PM 引用**，默认调用者已经持有。如果 hw_params 期间 master 实际处于 suspended（例如引用计数被提前 `put_autosuspend`），这些 MMIO 写会落在一个时钟已关的块上：写不生效、FIFO 不排空、15ms 后报 overflow，且**不会产生任何额外日志**。这与"帧同步检查曾经通过、随后 FIFO 突然不排空"的现象同样相容。
**反证/待验**：`UNATTACHED` 也可能只是"挂起态下的显示值"（v74-A 曾如此解释），需要一次独立的 attach 状态确认。
**判别实验**：E3（唤醒后立即看 attach 状态与枚举中断计数）。

### H4（证据弱，但必须留档）`-22` 的真实归属

已排除：`qcom_swrm_hw_params`（F5）、`mrr_kona_snd_hw_params`（不在 TDM 枚举范围）、`sdw_config_stream`（有 dev_err 但日志无）、q6afe 的 `tx slot not found`（有 dev_err 但日志无）。

剩余候选（均可能**静默**返回 -EINVAL）：
`sdw_slave_port_alloc()` / `sdw_slave_port_config()` 的端口校验、`snd_soc_dai_hw_params()` 对 DAI capability 的校验、ALSA 核心对 `period_size/buffer_size` 的校验（即**我们自己工具**传参不合规）。
**判别实验**：E4（打开 `dev_dbg` 或用 ftrace 抓 `__soc_pcm_hw_params` 返回值）。

> 按用户要求：**不在这四个里挑一个当结论**。H1 有结构性证据支撑，H2/H3 需要现场寄存器/attach 状态才能定，H4 属于"必须先定位再谈修复"的前置问题。

---

## 10. 下一轮最小化验证实验（v74-C，仍可不改内核）

按"信息量/风险"排序，全部为只读或单变量：

**E1 — 一条命令判定 H1（最高优先，10 秒）**

```sh
# 同时看：macro 的 runtime 状态、SWR 时钟的 enable 计数
for d in /sys/devices/platform/soc@0/*.codec; do
  echo "$d $(cat $d/power/runtime_status) $(cat $d/power/runtime_enabled)"
done
grep -E "lpass-rx-mclk|lpass-tx-mclk|rx-mclk|tx-mclk" /sys/kernel/debug/clk/clk_summary
```
判读：若 `3200000.codec`（rxmacro）为 `suspended` 而 `lpass-rx-mclk` 的 enable_cnt ≥ 1，则 H1 成立（"名义使能、实际未开"得到直接证据）。

**E2 — 判定 H2（唤醒后寄存器快照）**

- 先用 debugfs `qualcomm-registers` 取一次快照（**注意**：`swrm_reg_show()` 自带 `pm_runtime_get_sync`，会主动唤醒 master，属于有副作用的读取，必须单独授权后再做）；
- 与 v73b 启动日志中 init 后的状态对比 `CMD_FIFO_CFG`(0x…)、`COMP_CFG`、`MCP_FRAME_CTRL`、`MCP_CFG`、`WR_FIFO_DEPTH`。
- 若这些寄存器在唤醒后全为复位值 → H2 成立。

**E3 — 判定 H3（attach 与命令计数）**

- 在**保持 PCM 打开**的情况下读 `/sys/bus/soundwire/devices/sdw:3:*/status`；
- 同时统计 `dmesg | grep -c "sdw"` 的增量，看是否有枚举/alert。
- 若持续 `UNATTACHED` 且无枚举事件 → H3 成立。

**E4 — 定位 `-22`**

优先级最高的其实是**不碰内核**的那半：先确认我们工具传入的 `period_size/buffer_size` 是否满足 FE 的 hw 约束（FE 侧 `HW_REFINE` 已经成功，把 refine 回来的值原样提交即可排除工具因素）。
若排除工具因素，再启用 `dev_dbg`（soc-pcm.c:2247 那条会直接点名失败的 BE）——这需要构建，放到 v74-D。

**E5 — 只在 E1~E3 有结论后才考虑的最小修复方向（本轮不建议执行）**

- 若 H1 成立：方向是"在 RX master 恢复其 `iface` 时钟前先 `pm_runtime_get_sync` 对应的 macro"，具体落点是 `swclk_gate_enable()` 或 `swrm_runtime_resume()`。**但这会改驱动，须单独评审。**
- 若 H2 成立：方向是 resume 时重跑 `qcom_swrm_init()`（即走 `clock_stop_not_supported` 那条分支的等价路径）。
- 若 H3 成立：方向是"恢复前先重新枚举"，而不是改 FIFO 等待时间（15ms 不是根因，只是症状）。

---

## 11. 未解决问题（明确留白）

1. `hw_params = -22` 的确切返回点（H4）。
2. swr1 究竟是被**哪一次**对 `wcd_rx` 的寄存器访问唤醒的（只知道必属这一类）。
3. `UNATTACHED` 到底是"挂起态的显示值"还是"真的没挂上"（v74-A 的解释未经验证）。
4. TX 侧 FIFO 不排空的硬件层面原因（H2 与 H3 尚未分离）。
5. `dapm_pop_time = 0`、`bias_level = Off` 说明 DAPM 图从未上电 —— 这与 `hw_params` 失败是自洽的，但不能反过来当证据使用。

---

## 12. 本轮合规声明

- 未修改任何 DTS / 驱动源码；未构建；未刷机。
- 未对设备执行任何写操作；未读取 `qualcomm-registers`（因该 debugfs 项的 `show` 会执行 `pm_runtime_get_sync`，属于改变 runtime PM 状态的操作）。
- 未调整时钟、未改动 runtime PM 配置。
- 设备当前状态与 v74-A 结束时一致（`MultiMedia1 Mixer TX_CODEC_DMA_TX_3 = 1`，电源状态由 runtime PM 自行管理）。

---

## 附：本轮引用的源码位置索引

```
drivers/soundwire/qcom.c
  429  swrm_wait_for_wr_fifo_avail()       441 判据   447 溢出报错
  481  qcom_swrm_cmd_fifo_wr_cmd()         498 检查   507 usleep(150)
  529  qcom_swrm_cmd_fifo_rd_cmd()         541 忽略返回值
  860  swrm_wait_for_frame_gen_enabled()   875 dev_err
  880  qcom_swrm_init()                    949 忽略帧同步  953 wr_fifo_depth
 1337  qcom_swrm_startup()                1355 qcom_swrm_shutdown()
 1416  qcom_swrm_get_port_config()        1449 pconfig = nports+1
 1533  qcom_swrm_probe()                  1551 寄存器通路选择  1566 audio_cgcr
 1704  swrm_runtime_resume()              1715 clk enable(忽略)  1744 CLK_START
 1758  帧同步检查                          1760 exit_clk_stop    1767 return 0
 1769  swrm_runtime_suspend()             1793 clk_disable

drivers/soundwire/bus.c
  612  sdw_nread()  pm_runtime_get_sync(&slave->dev)
  643  sdw_nwrite() 同上
 ~1990 sdw_bus_exit_clk_stop()  跳过非 ATTACHED / 无 slave 直接 return 0

drivers/soundwire/stream.c
  sdw_stream_add_slave()   —— 本版本会自行分配 m_rt，不再要求 master 先到
  sdw_config_stream()      —— 两个 EINVAL 分支均有 dev_err

sound/soc/soc-pcm.c
  975  pinctrl_pm_select_default_state()
  978  snd_soc_pcm_component_pm_runtime_get()
 1291  soc_pcm_hw_params() → __soc_pcm_hw_params()（codec 先于 cpu）
 2192  dpcm_be_dai_hw_params()   2247 dev_dbg "failed at %s (%d)"

sound/soc/soc-component.c
 1097  snd_soc_pcm_component_hw_params()  for_each_rtd_components
 1187  snd_soc_pcm_component_pm_runtime_get()

sound/soc/codecs/lpass-rx-macro.c
 1670  rx_regmap_config (cache_type = REGCACHE_FLAT)
 3669  swclk_gate_enable()   —— 无 pm_runtime_get_sync
 3912  pm_runtime_enable()
 3969  rx_macro_runtime_suspend()  —— regcache_cache_only(true)
 3983  rx_macro_runtime_resume()   —— 无 SWR reset / 无 SWR_CLK_EN

sound/soc/codecs/lpass-tx-macro.c
 2146  swclk_gate_enable()
 2365  pm_runtime_enable()
 2402  tx_macro_runtime_suspend()
 2416  tx_macro_runtime_resume()   —— RESET_SWR + SWR_CLK_EN + regcache_sync

sound/soc/codecs/wcd938x.c
 3268  wcd938x_codec_hw_params() → sdw_priv[dai->id]
 3350  sdw_priv[AIF1_PB] = rxdev;  sdw_priv[AIF1_CAP] = txdev
 3355  device_link_add(rxdev, txdev, DL_FLAG_PM_RUNTIME)
 3386  wcd938x->regmap = sdw_priv[AIF1_CAP]->regmap   （CSR 走 TX）

sound/soc/qcom/mrr-kona.c
   63  mrr_kona_snd_hw_params()  —— 仅 TDM 枚举范围生效，其它 return 0
  112  mrr_kona_be_hw_params_fixup()  —— rate=48k, ch=4(TX_3)/2, S16_LE
  244  mrr_kona_be_ops
```
