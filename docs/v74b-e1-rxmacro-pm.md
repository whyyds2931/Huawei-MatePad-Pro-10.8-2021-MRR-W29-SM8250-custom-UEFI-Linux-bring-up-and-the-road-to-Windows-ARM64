# v74-B / E1：RX Macro Runtime PM 与时钟门控实测

- 日期：2026-11-16
- 设备：Huawei MatePad Pro 10.8 2021（MRR-W29 / SM8250-AC），运行 v73b，**未重启、未刷机、未改内核/DTS**
- 本轮性质：**只读观测**。对设备只做了两类操作：读 sysfs/debugfs 计数器，以及重复执行 `pcmcap cap 1`（与 v74-A 完全相同的开流尝试）
- 证据等级：`[源码]` 内核源码原文 / `[设备]` 实机实测 / `[推测]` 由两者推断，未直接观测

---

## 0. 结论摘要

1. **H1（rxmacro 处于 cache-only，`SWR_CLK_EN` 只写进缓存）在机制上被推翻。** `clk_core_prepare()` 在调用 `ops->prepare` **之前**先 `clk_pm_runtime_get()` → `pm_runtime_resume_and_get(macro_dev)`（`[源码]` clk.c）。而 rx/tx macro 都是**先** `pm_runtime_enable()`、**后**注册 mclk 输出（`[源码]` lpass-rx-macro.c:3912/3914、lpass-tx-macro.c:2365/2367），所以该时钟的 `rpm_enabled = true`，PM 引用一定发生在写寄存器之前。写 `SWR_CONTROL` 时设备已被唤醒、regmap 已退出 cache-only。
2. **另一项方法学发现（对本轮结论影响更大）：`/sys/kernel/debug/clk/clk_summary` 不是被动读。** 它先 `clk_pm_runtime_get_all()`（`[源码]` clk.c:3336），再对每个有 `is_enabled` 的时钟调 `clk_core_is_enabled()`（clk.c:3310）。实测：用 v1 采样器（含 clk_summary）时三个 macro 在 `suspended`/`active` 间来回翻；换成纯计数器采样后，12 秒内一动不动。**v74-B 报告里任何引用 `clk_summary` 的“时钟已使能”观测，都带有 PM 副作用，不能作为“硬件时钟在跑”的证据。**
3. **“缺少 AFE 宏投票”这一候选被排除。** `LPASS_HW_MACRO` / `LPASS_HW_DCODEC` 的 enable 计数在 swr2 恢复的同一瞬间由 3 → 4，随后保持。
4. **“TX/RX 两个 master 故障模式结构性不同”这一结论不成立，需更正。** 统计全部 13 轮：swr2 帧同步失败 4 次 / 通过 8 次（概率性）；swr1 失败 7 次 / 通过 0 次（从未通过）；而 **swr2 的命令 FIFO 溢出是 12/12，与帧同步结果无关**。
5. **新的不变量**：`swrm_wait_for_wr_fifo_avail` 不是判“溢出标志位”，而是判 **`SWRM_WR_CMD_FIFO_CNT` 在 15 ms 内始终等于 `wr_fifo_depth`**（`[源码]` qcom.c:429-453），即**命令始终无人消费**。这是目前唯一 100% 复现的失败点。
6. 全部软件可见的电源/时钟/投票状态在失败瞬间**都是正确的**，因此下一步必须做寄存器级观测（E2）或隔离 resume 路径（E1.5），二者都需要你授权。

---

## 1. 为什么必须改成“两段 + 高频”采样

你提出的 E1-A/E1-B 分段是对的，但实测后发现还不够——**macros 的 PM 状态本身会漂移**。第一版采样器（v1，每 0.5 s）在纯 idle 下就抓到了翻转：

```
2913.34 suspended suspended suspended suspended suspended lpass-tx-mclk=0/0/N lpass-rx-mclk=0/0/N
2913.93 active    active    active    suspended suspended lpass-tx-mclk=0/0/N lpass-rx-mclk=0/0/N
```

30 秒纯 idle 采样里，三个 macro 反复 `suspended ↔ active`，而两个 SoundWire master 始终 `suspended`、mclk 计数始终 0。中断计数在 8 秒内完全不变（`wcd938x` 全 0、`soundwire` 停在 6），排除 IRQ 驱动。

做了控制实验后定位到采样动作本身：

| 采样内容 | 12 秒结果 |
|---|---|
| 只读 `power/runtime_status` | **全程 suspended，零翻转** |
| 读 `clk_summary` 后再读状态 | 翻转复现 |

源码给出机制 `[源码]`：

```c
/* drivers/clk/clk.c : clk_summary_show() */
ret = clk_pm_runtime_get_all();            // 3336：对 clk_rpm_list 里每个 provider 做 pm_runtime_get_sync
...
if (c->ops->is_enabled)                    // 3310
        seq_printf(s, " %5c ", clk_core_is_enabled(c) ? 'Y' : 'N');
```

`clk_rpm_list` 的入列条件是 `dev && pm_runtime_enabled(dev)`（`clk_pm_runtime_init()`，clk.c:207）。三个 macro 都是时钟 provider 且都 `pm_runtime_enable()` 过，因此**一次 `clk_summary` 读 = 同时唤醒三个 macro**，然后靠 autosuspend 再落回去。这解释了“为什么三个总是同时翻”。

**教训（会写进后续所有实验规范）**：本树里 `clk_summary` 是“带副作用的观测”。要看时钟状态，用每时钟目录下的纯计数器：

```
/sys/kernel/debug/clk/<name>/clk_enable_count      # core->enable_count
/sys/kernel/debug/clk/<name>/clk_prepare_count     # core->prepare_count
```

这两个只读计数器，不调 `is_enabled`、不取 PM 引用。

---

## 2. 采样器演进（最终版为 PM 中性）

| 版本 | 内容 | 问题 |
|---|---|---|
| v1 `e1-sampler.sh` | 5 设备状态 + `clk_summary` | **非被动**，自己唤醒 macro |
| v2 `e1s2.sh` | 5 设备状态 + 4 个纯计数 | 被动，但 0.2 s 分辨率不足 |
| v3 `e1s3.sh` | 同上 + **边沿触发**（只记变化） | 可上到 20 ms 且不刷屏 |
| v4 `e1s4.sh` | v3 + `LPASS_HW_MACRO/HW_DCODEC/TX_CORE_MCLK/TX_CORE_NPL_MCLK` 计数 | 用于查投票 |

v1→v4 均为设备端 sh 脚本，源码在 `tools/v74b/`。

---

## 3. E1-A：基线（control=1，无 PCM 操作）

`[设备]` 12 次 × 1 s，v2 采样器：

```
3113.60 .. 3124.98   rxm=suspended txm=suspended vam=suspended swr1=suspended swr2=suspended
                     rxprep=0 rxen=0 txprep=0 txen=0        （12 行完全一致）
```

**结论**：仅把 `MultiMedia1 Mixer TX_CODEC_DMA_TX_3` 置 1（v74-A 已完成），不会引起任何 PM 或时钟变化。DAPM 里那条 path 是纯软件标志位，不触碰硬件电源。

---

## 4. E1-B：开流失败瞬间

### 4.1 0.2 s 窗口（v2，3133 秒这轮）

```
3133.57  suspended suspended suspended suspended suspended  0 0 0 0
3133.82  suspended ACTIVE    active    suspended resuming   0 0 1 1   ← swr2 正在 resume；txmacro 已 active，tx-mclk 已 prepare
3134.06  active    active    active    active    active     1 1 1 1
3137.60  active    ..        ..        suspending suspending 1 1 1 1
3137.83  suspended ..        ..        suspended  suspended   0 0 0 0
```

同期 dmesg：

```
3133.887200  3230000: swrm_wait_for_frame_gen_enabled: link status not disconnected
3133.907105  3230000: link failed to connect
3133.934314  3230000: swrm_wait_for_wr_fifo_avail err write overflow
3134.001610  3210000: swrm_wait_for_frame_gen_enabled: link status not disconnected
3134.022880  3210000: link failed to connect
3137.636372  3230000: swrm_wait_for_wr_fifo_avail err write overflow      ← 挂起阶段
```

### 4.2 20 ms 边沿窗口（v3，3292 秒，连续三次尝试）

```
3291.46 suspended suspended suspended suspended suspended 0 0 0 0
3292.45 suspended suspended suspended suspended resuming  0 0 1 1
3292.50 suspended ACTIVE    active    suspended resuming  0 0 1 1
3292.55 ACTIVE    active    active    resuming  active    1 1 1 1
3292.61 active    active    active    active    active    1 1 1 1
3295.94 active    active    active    suspending active   1 1 1 1
3296.01 active    active    active    suspended  active   0 0 1 1
3296.09 suspended active    active    suspended  active   0 0 1 1
3296.70 ACTIVE    active    active    resuming   active   1 1 1 1
3296.77 active    active    active    active     active   1 1 1 1
3300.49 active    active    active    suspending suspending 1 1 1 0
3300.56 active    suspended active    suspending suspended  1 1 0 0
3300.63 suspended suspended suspended suspended  suspended  0 0 0 0
```

对应 dmesg（注意第 1 次的顺序）：

```
3292.523137  3230000: swrm_wait_for_frame_gen_enabled: link status not disconnected
3292.531689  3230000: link failed to connect
3292.549613  3230000: swrm_wait_for_wr_fifo_avail err write overflow       ← 在帧同步失败之后
3292.604013  3210000: swrm_wait_for_frame_gen_enabled: link status not disconnected
3292.607634  3210000: link failed to connect
3296.676515  3230000: swrm_wait_for_wr_fifo_avail err write overflow       ← 这次帧同步通过了
3296.731767  3210000: swrm_wait_for_frame_gen_enabled: link status not disconnected
```

**这个顺序本身就是 `else` 分支的证据**：`if (clock_stop_not_supported)` 分支里 `qcom_swrm_init()` 在帧同步检查**之前**跑，init 会写一串 FIFO 命令；若走该分支，overflow 必然出现在帧同步报错**之前**。实测是之后 —— 说明走的是 `else` 分支（resume **不重跑** `qcom_swrm_init()`），overflow 来自帧同步检查之后的 stream 配置写入。

### 4.3 20 ms 窗口 + 投票计数（v4，3411 秒）

```
3410.24 suspended suspended suspended suspended txprep=0 txen=0 HW_MACRO=3 HW_DCODEC=3 TX_MCLK=0 TX_NPL=0
3411.22 suspended suspended suspended suspended txprep=0 txen=0 HW_MACRO=3 HW_DCODEC=3 TX_MCLK=4 TX_NPL=2
3411.29 suspended ACTIVE    suspended ACTIVE    txprep=1 txen=1 HW_MACRO=4 HW_DCODEC=4 TX_MCLK=6 TX_NPL=4
3411.38 ACTIVE    active    ACTIVE    active    txprep=1 txen=1 HW_MACRO=4 HW_DCODEC=4 TX_MCLK=6 TX_NPL=4
```

```
3411.306174  3230000: swrm_wait_for_frame_gen_enabled: link status not disconnected
3411.315199  3230000: link failed to connect
3411.333226  3230000: swrm_wait_for_wr_fifo_avail err write overflow
3411.387807  3210000: swrm_wait_for_frame_gen_enabled: link status not disconnected
```

**结论**：swr2 恢复时，AFE 宏投票已持有（3→4）、TX 宏 MCLK 已在跑（`TX_CORE_MCLK` 4→6）、iface 时钟已 prepare+enable，**该给的全给了，FIFO 依然不排空**。

---

## 5. 恢复/挂起顺序（源码逐步，含被忽略的返回值）

`swrm_runtime_resume()` `[源码]` qcom.c:1704：

```
1. if (ctrl->wake_irq > 0) disable_irq_nosync(wake_irq)
2. clk_prepare_enable(ctrl->hclk)                     ← 返回码被丢弃
      注意：ctrl->hclk 其实是 DT 的 "iface" 时钟（qcom.c:1585 devm_clk_get(dev,"iface")）
      这一步内部：clk_pm_runtime_get(iface core) → pm_runtime_resume_and_get(<macro>)
                  → macro runtime_resume → ops->prepare = swclk_gate_enable()
                  → clk_prepare_enable(macro->mclk) + rx/tx_macro_mclk_enable() + 写 SWR_CONTROL
3. 分支：
   (a) clock_stop_not_supported：SW_RESET → qcom_swrm_init() → 帧同步检查 → 等枚举 → 读 slave 状态
   (b) else（实测走这条）：reset_control_reset(audio_cgcr)（DT 无 resets，实际为 NULL）
        → 写 SWRM_MCP_BUS_CTRL = SWRM_MCP_BUS_CLK_START
        → 清/设中断掩码 → 帧同步检查（失败只 dev_err）→ sdw_bus_exit_clk_stop()
4. return 0                                            ← 恒定成功
```

由此得到的事实：

- `ctrl->hclk` 与 `ctrl->iface` 是同一个时钟（驱动里只取了 `"iface"`，变量名沿用 hclk）。这解释了为什么 `lpass-tx-mclk` 的 prepare 计数随 resume/suspend 精确 0↔1 翻转。
- 第 2 步已经把 macro 唤醒并写好 `SWR_CONTROL`，第 3 步才开始写 master 寄存器。**H1 的前提（写时还在 cache-only）不成立。**
- `swrm_runtime_suspend()` 末尾 `clk_disable_unprepare(ctrl->hclk)`（qcom.c:1798），对应计数回落。

---

## 6. H1 判定：推翻

| 判据 | 结果 |
|---|---|
| `clk_core_prepare()` 是否在 `ops->prepare` 前取 PM 引用 | **是**（`[源码]` clk.c：`ret = clk_pm_runtime_get(core); ... ret = core->ops->prepare(core->hw);`） |
| 该时钟 `rpm_enabled` 是否为真 | **是**（`pm_runtime_enable()` 在 3912/2365，`register_mclk_output()` 在 3914/2367，注册时已启用） |
| 实测是否观察到 macro 在 prepare 期间/之前变为 active | **是**（3292.50 txmacro active；3292.55 rxmacro active，同窗口 rxprep 0→1） |
| 是否观察到“计数=1 而设备仍 suspended 持续” | 否（只有一个 20 ms 采样点 3292.45 出现 `txprep=1` 与 `txm=suspended` 同帧，属采样时间戳与被读字段先后不一致，见 §10） |

**判定：H1 不成立。** 需要强调这不是“没证据”，而是机制层面被排除：`swclk_gate_enable` 一旦被调用，设备必然已经醒了。

---

## 7. 被一并排除的其他候选

| 候选 | 结论 | 依据 |
|---|---|---|
| rxmacro 未 resume 导致 SWR 时钟没开 | 排除 | 设备确实被 resume（3292.55 active），且 `rxprep` 0→1 |
| LPASS 宏投票缺失 | 排除 | `HW_MACRO`/`HW_DCODEC` 在 swr2 恢复同刻 3→4（3411.29） |
| 宏 MCLK 没跑 | 排除 | `LPASS_CLK_ID_TX_CORE_MCLK` 4→6、`TX_CORE_NPL_MCLK` 2→4 |
| DTS 资源差异（两个 master） | 排除 | `&swr1`/`&swr2` 与主线 `sm8250-mtp.dts` 逐字符相同（v74-B §7） |
| `rxmacro` 的 mclk 指向 RX 专用时钟、TX 侧却是 TX 专用 | **撤回** | 实测读到“RX 计数为 0”是我读错节点名：`rxmacro` 的 `"mclk"` 在 DT 里就指向 `LPASS_CLK_ID_TX_CORE_MCLK`（sm8250.dtsi:2706，与 MTP 一致） |

---

## 8. 一条必须更正的结论

v74-B §0.1 写的是“swr2 与 swr1 故障模式不同，必须分开处理”。把本次开机以来**全部 13 轮**统计后：

| 指标 | 3230000（TX，capture 实际使用） | 3210000（RX，不在卡内） |
|---|---|---|
| 帧同步检查失败 | 4 次（1720.36、3133.89、3292.52、3411.31） | **7 次，无一次通过** |
| 帧同步检查通过 | 8 次 | 0 次 |
| 命令 FIFO 不排空 | **12/12** | 未直接体现（其失败在帧同步阶段就被记录） |

正确表述应是：**swr1 的帧同步从未成功；swr2 的帧同步是概率性的；而 swr2 的 FIFO 不排空是 100% 的**。把“帧同步失败”和“FIFO 不排空”当成同一个故障的两种表现，是错的——3296 那一轮帧同步通过、FIFO 依然溢出，直接证伪。

`swrm_wait_for_frame_gen_enabled()` 的打印是 `"link status not %s"`，`connected`/`disconnected` 二选一，所以 **`link status not disconnected` 表示帧使能位为 0**，不是“链路不是断开状态”。上一份报告引用此句时没有拆开这个双重否定，容易读反。

---

## 9. FIFO 不排空的精确语义

`[源码]` qcom.c:429-453：

```c
fifo_outstanding_cmds = FIELD_GET(SWRM_WR_CMD_FIFO_CNT_MASK, value);
if (fifo_outstanding_cmds < ctrl->wr_fifo_depth)
        return 0;                       /* 有空间 */
...
} while (fifo_retry_count--);           /* 30 × 500us ≈ 15 ms */

if (fifo_outstanding_cmds == ctrl->wr_fifo_depth) {
        dev_err_ratelimited(ctrl->dev, "%s err write overflow\n", __func__);
        return -EIO;
}
```

所以这句日志的含义是：**15 ms 内 `WR_CMD_FIFO_CNT` 始终顶在 `wr_fifo_depth`**，即 master 完全没有消费命令。它不是“写溢出标志位被置起”。

同一函数被 `qcom_swrm_cmd_fifo_wr_cmd()` 调用，而其返回值**在 `qcom_swrm_cmd_fifo_rd_cmd()` 里被丢弃**（qcom.c:541），所以 FIFO 不可用并不会阻止后续流程继续跑——这正好对应“帧同步失败后仍继续、再报 overflow”的日志顺序。

---

## 10. 剩余候选（按证据强度排序）

| 编号 | 候选 | 证据强度 | 说明 |
|---|---|---|---|
| **H4** | `else` 分支 resume **不重跑** `qcom_swrm_init()`，master 的帧/命令配置在 suspend 后未被重新建立 | **中高** | 唯一 100% 复现的点在命令 FIFO，而 init 正是配置 `CMD_FIFO_CFG` / `MCP_FRAME_CTRL` 的地方；且启动时 slave 能枚举成功（1.03 s）说明**同一条路径在 probe 时是好的**，差别恰好是 probe 调了 init、resume 没调 |
| **H5** | `WR_CMD_FIFO_CNT` 读到的是饱和值（块未真正被时钟驱动），导致“永远等于 depth” | 中 | 与 H4 不互斥；只能用寄存器读区分 |
| **H6** | `SWRM_MCP_BUS_CTRL` 的 EE/归属位对实际硬件版本不对（DT 声明 v1.5.1，实际可能更高），bus clock 从未真正 start | 中低 | 需要读 `MCP_BUS_CTRL` 回读值；不能靠兼容性字符串推断 |
| H7 | macao 的 `SWR_CLK_EN` 位虽写入但被 macro 内部复位清除 | 低 | 与 H1 类似但机制不同，需读 `CDC_*_CLK_RST_CTRL_SWR_CONTROL` |

**一个必须记录的未解释样本**：3292.45 那一帧出现 `txprep=1` 而 `txmacro=suspended`。20 ms 分辨率下，状态与计数是分两次读的（相差约 1–10 ms），无法判定是采样竞态还是 `rpm_enabled` 实际为假。H1 的推翻主要建立在**源码顺序 + 宏的 active 观测**上，这一样本留待 E2 复核。

---

## 11. 下一轮最小实验（均需你授权，本轮未执行）

### E1.5（推荐先做，最便宜，不读寄存器）

只对 **swr2** 单独关掉 runtime PM，隔离“resume 路径”与“总线本身”：

```sh
echo on > /sys/devices/platform/soc@0/3230000.soundwire/power/control
# 然后 ./pcmcap cap 1；观察是否仍报 write overflow
echo auto > /sys/devices/platform/soc@0/3230000.soundwire/power/control   # 恢复
```

- 若 **overflow 消失**：故障在 resume 路径（H4），init 缺失是主因，修复方向明确（resume 后补 `qcom_swrm_init()` 或搬动帧检查位置）。
- 若 **overflow 仍在**：与 resume 无关，直接进 E2。

注意：这是一次**状态写入**（sysfs `power/control`），可完全回退，不改内核/DTS。

### E2（寄存器三时点快照）

在 E1.5 之后，若仍失败，读以下寄存器在“resume 前 / resume 后 / 失败后”三个时点：

- `SWRM_MCP_BUS_CTRL`（bus clock 是否真 start）
- `SWRM_MCP_FRAME_CTRL_BANK0`（帧率/形状是否还在）
- `SWRM_COMP_CFG`、`SWRM_CMD_FIFO_STATUS`（`WR_CMD_FIFO_CNT` 原始值）
- `CDC_RX/TX_CLK_RST_CTRL_SWR_CONTROL`（`SWR_CLK_EN` 位）

**代价**：会 `pm_runtime_get_sync`（`qualcomm-registers` 的 show 路径），即会改变现场。所以必须与 E1.5 分开做，且每轮之间等 autosuspend 落定。

---

## 12. 已证实事实 / 未证实推断

**已证实（`[设备]`）**
1. control=1 本身不引起任何 PM/时钟变化（E1-A，12 s 稳定）。
2. 开流时 PM 顺序：swr 先 `resuming` → macro 变 `active` → 计数 0→1 → 全部 active。
3. swr2 的 FIFO 不排空 12/12，与帧同步结果无关。
4. swr1 帧同步 7/7 失败。
5. AFE 宏投票、TX 宏 MCLK 在失败瞬间均为使能态。
6. 失败后约 3 s 全部回落到 `suspended`、计数归零（无泄漏）。

**已证实（`[源码]`）**
7. `clk_summary` 读会取 PM 引用并调用 `is_enabled`。
8. `clk_core_prepare()` 在 `ops->prepare` 前取 PM 引用；宏在注册时钟前已 `pm_runtime_enable()`。
9. `ctrl->hclk` 实为 DT 的 `"iface"` 时钟。
10. resume 走 `else` 分支（日志顺序证明），且该分支不调用 `qcom_swrm_init()`、帧同步失败不阻断流程、函数恒返回 0。
11. FIFO 日志语义 = 15 ms 内 `WR_CMD_FIFO_CNT` 顶在 depth。

**未证实（`[推测]`）**
12. 谁唤醒了 `wcd_rx`（swr1 上唯一的 slave）。只能确定不是 master 自身 `pm_runtime_get`（只有 startup 与 debugfs 两处）。
13. H4/H5/H6/H7 的具体归属。
14. `hw_params = -22` 的返回点（v74-B 已列排除项，本轮仍未定位）。

---

## 13. 现场状态与回滚

- 未修改内核、DTS、DTB，未构建、未刷机。
- 设备上多出 `/tmp` 下若干脚本与日志，以及 v74-A 遗留的 control=1（重启自动回 0）。
- 恢复 control：`/tmp/pcmctl set "MultiMedia1 Mixer TX_CODEC_DMA_TX_3" 0`
- 本轮数据：`logs/v74b-e1b.txt`（488 行 / 35,041 B / `9a38c7a4…edbd7b`），含 dmesg 尾 300 行 + 4 份采样日志；采样器源码 `tools/v74b/e1-sampler.sh`、`e1s2.sh`、`e1s3.sh`、`e1s4.sh`。
- 附带说明：`serial-pull-b64.ps1` 的 `-Size` 参数要传 **base64 字符数**，传 gz 字节数会得到 0 字节；另第一次打包的 tar 在传输中被截断（`Unexpected EOF`），已改用小块重取。
