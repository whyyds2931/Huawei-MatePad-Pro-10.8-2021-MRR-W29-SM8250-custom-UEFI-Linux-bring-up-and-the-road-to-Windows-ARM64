# v74-E：重启后的首次快照与 resume 起帧的确定性失败

- 时间：2026-11-17 01:14 起
- 设备：MRR-W29，内核 v73b（未改一行，未刷机），`uptime` 从 0 计起
- 目的：按 v74-D 的"重启三态判别"，在**无历史累积的干净现场**上取寄存器状态与 resume 成败
- 协议：`suspended` 态下 dump（会自触发一次 resume）→ 4 次 `auto → on → auto`（零 dump）→ 读 dmesg / interrupts / sysfs
- 证据：`logs/v74e-cold-snapshot.tar`（`cold.txt` 1489 行、18,391 B，sha256 解出 `71e8b719…`；base64 `15630a82…`，PC 侧逐字节一致）

---

## 0. 结论摘要

| 编号 | 结论 | 强度 |
|---|---|---|
| **E-1** | **重启后 4 次 resume，起帧失败 4 / 成功 0。** 不是概率性，是确定性失败 | **确定**（`linkfailed` 1→2→3→4，逐次 +1） |
| **E-2** | **probe 的完整 `qcom_swrm_init()` 成功起帧。** probe 期无 `link status not disconnected`，而该日志只在失败时打印 | **确定**（源码 + 日志双向） |
| **E-3** | **起帧失败与 FIFO 占用无关。** 失败时 `0x30C[12:8] = 1`，深度 16 | **确定** |
| **E-4** | **起帧失败与累积历史无关。** 冷启动第一次 resume 即失败，此前只有 1 次 autosuspend | **确定** |
| **E-5** | 因此"FIFO 棘轮"是**后果**不是原因；H-8 的"概率性时序竞争"被削弱为"分支 B 恢复不足" | **高** |
| **E-6** | 但 E2 那条 `count 16→0` 的账目**仍未解释**，它是唯一一次"命令真被消费"的证据。见 §5 | **未解矛盾** |

一句话：**同一份代码，probe 时能把帧起来，resume 时 4/4 起不来；而 resume 走的是另一条精简分支。**

---

## 1. 冷启动基线（零副作用读）

```
uptime            79.40 s
dmesg             646 行（与 v73b 启动行数一致）
write overflow    0
link failed       0
soundwire 全部消息：仅 4 条 probe 期端口数 mismatch
  [1.284873] 3210000: din-ports (0) mismatch with controller (1)
  [1.286863] 3210000: dout-ports (5) mismatch with controller (6)
  [1.299170] 3230000: din-ports (5) mismatch with controller (6)
  [1.300159] 3230000: dout-ports (0) mismatch with controller (1)
control=auto  runtime_status=suspended  autosuspend_delay_ms=3000
```

`runtime_status=suspended` 且 `uptime` 只有 79 s ⇒ probe 完成后已经历过一次 autosuspend。**overflow = 0** 说明那次 suspend 的广播命令正常进了 FIFO（那次 count 从 0 → 1，远小于 16）。

---

## 2. 首次快照：dump 自触发的那次 resume 就失败了

采样时刻：`PRE up=102.21`（suspended）→ dump 18,391 B → `POST up=102.29`（active）。窗口 80 ms，dump 期间 `pm_runtime_get_sync` 把设备钉在 active。

窗口内 dmesg 新增（这是**重启后第一次 resume**）：

```
[102.217124] COLD pre                                       ← 我自己写的 kmsg 锚点
[102.277834] 3230000.soundwire: swrm_wait_for_frame_gen_enabled: link status not disconnected
[102.278424] 3230000.soundwire: link failed to connect
[102.279835] 3230000.soundwire: qcom_swrm_irq_handler: SWR read FIFO underflow fifo status 0x1400010f
[102.291823] ... 同上
[102.294919] ... 同上
[102.298185] ... 同上
[102.301261] COLD post
```

**第一次 resume 就失败。** 3 条 `underflow` 是 dump 遍历寄存器区间读 FIFO 端口造成的（v74-D 已定性），它们打印的 `0x1400010f` 与 dump 里 `0x30C` 的值**逐位相同**，互为校验。

寄存器（关键 12 个）：

| 地址 | 值 | 含义 |
|---|---|---|
| `0x004` | `0x03` | `COMP_CFG`：ENABLE=1 + IRQ 脉冲 |
| `0x014` | **`0x08`** | `COMP_STATUS`：**bit0（FRM_GEN_ENABLED）= 0** |
| `0x100` | `0x36840c1` | `COMP_PARAMS`：WR FIFO 深度 **16** |
| `0x104` | `0x03` | — |
| `0x200` | `0x00` | 中断状态**全清**（E2 曾经是 `0x80080020`） |
| `0x204` | `0x1ffff` | 中断使能全开 |
| `0x300` / `0x304` | `0x00` | 写/读命令端口 |
| `0x30c` | **`0x1400010f`** | `[12:8] = 1` ← **FIFO 只有 1 条** |
| `0x314` | `0x80000007` | `CMD_FIFO_CFG` 正常 |
| `0x370` | `0x01` | 未定义寄存器（E2 时 0x00） |
| `0x1044` | `0x00` | `MCP_BUS_CTRL` 读回 0（CLK_START 自清脉冲，读不回证据） |

`0x328 / 0x344 / 0x360` 与 `0x30c` 值相同（步长 0x1C 的别名块），不单列。

---

## 3. 重复性：4/4 全失败

零 dump 成本（失败必打日志，成功不打），`auto → on → auto` 各 1 轮：

| 轮 | `runtime_status` | `link failed` 累计 | uptime |
|---|---|---|---|
| （dump 触发） | active | 1 | 102.28 |
| R1 | active | **2** | 212.19 |
| R2 | active | **3** | 218.31 |
| R3 | active | **4** | 224.39 |

**4 次 resume，4 次失败，0 次成功。** 每次驻留约 5 s（含 sleep 5 + autosuspend 3 s 的余量）。

结束状态：`control=auto`、`suspended`、`linkfail=4`、`overflow=0`。

---

## 4. 与 probe 的对照：这就是全部的分歧点

`swrm_wait_for_frame_gen_enabled()`（`qcom.c:855-878`）只在**失败**时 `dev_err`：

```c
} while (retry--);
dev_err(ctrl->dev, "%s: link status not %s\n", __func__,
        comp_sts & SWRM_FRM_GEN_ENABLED ? "connected" : "disconnected");
return false;
```

`qcom_swrm_init()` 末尾无条件调用它（`qcom.c:951`），返回值被丢弃。**probe 期的 dmesg 里这条日志是 0 条** ⇒ probe 时 `comp_sts & BIT(0)` 在 100×500 µs 内被看到过 ⇒ **init 成功起帧**。

于是：

| 路径 | 实际写了什么（引自源码） | 结果 |
|---|---|---|
| **probe → `qcom_swrm_init()`** | `FRAME_CTRL` → `ENUMERATOR_CFG` → `INT_MASK` → `MCP_CFG`(no pings) → **`MCP_BUS_CTRL = CLK_START`** → `CMD_FIFO_CFG` → `COMP_CFG=ENABLE` → `COMP_CFG=IRQ_PULSE` → `INT_CLEAR=0xFFFFFFFF` → `INT_CPU_EN` → `COMP_CFG=0x03` → **等帧** | **起帧成功** |
| **resume 分支 B**（`qcom.c:1728-1762`） | `reset_control_reset`（本板空操作）→ **`MCP_BUS_CTRL = CLK_START`** → `INT_CLEAR=MASTER_CLASH` → `INT_MASK` → `INT_CPU_EN` → 等 100 µs → **等帧** → `sdw_bus_exit_clk_stop` | **4/4 失败** |

两处**只属于 init、分支 B 完全没有**的动作：

1. `SWRM_MCP_FRAME_CTRL_BANK_ADDR(0)` —— 帧的 rows/cols 参数
2. `SWRM_ENUMERATOR_CFG = 1` —— 自动枚举使能
3. `SWRM_MCP_CFG` 的 no-pings 改写
4. `COMP_CFG` 的三步写序列（`0x01` → `0x02` → `0x03`）
5. `INT_CLEAR = 0xFFFFFFFF`（分支 B 只清 `MASTER_CLASH_DET` 一位）

而 E3-A3 已实测：`FRAME_CTRL`、`ENUMERATOR_CFG`、`CMD_FIFO_CFG`、`COMP_CFG` 在 resume 后**值都还在**（跨 suspend 保留）。所以"配置丢失"不是原因——**问题不是"少了配置"，而是"有了配置也起不来"**。

**唯一还留在分支 B 手里的动作，就是那条 `MCP_BUS_CTRL = BIT(1)` 自清脉冲，而它 4/4 没起效。**

### 4.1 一处此前没被注意的顺序差异

init 里 `CLK_START` 脉冲（`qcom.c:915`）发生在 **`COMP_CFG.ENABLE` 置位之前**（`:929`，且 `:932` 又把 ENABLE 清掉，`:945` 才最终 `0x03`）。
分支 B 里脉冲（`:1744`）发生在 `COMP_CFG` **保持为 `0x03`（ENABLE=1）** 的状态下。

即：**init 是在"控制器未使能"时发时钟启动脉冲，resume 是在"控制器已使能"时发同一个脉冲。** 这两者的硬件行为是否等价，源码无从判断，但这是两条路径**唯一一个"动作相同、前置状态不同"的点**，比"延时不够"更值得作为下一步的观测对象。

---

## 5. 一个我没有解决的矛盾（必须写在明处）

E2（重启之前）读到：`0x30C = 0x00`（FIFO 空）+ `0x200 = 0x80080020`（含 `BIT(19) CMD_IGNORED_AND_EXEC_CONTINUED`）。

而 E1.5 结束时的两次 `write overflow` 说明 FIFO 曾经到过 16。从 E1.5 结束到 E2 的 dump 之间，**只有一次 resume**（由那次 dump 自己触发）。

⇒ 要让 `16 → 0`，那次 resume 必须**真的把命令发出去了**，且 `BIT(19)` 正是硬件回报"命令被执行但被忽略"。这与本轮 `4/4 失败` 直接冲突。

三种可能，我不选定：

| 可能 | 内容 | 可检验性 |
|---|---|---|
| **M-1** | 那次 resume **确实**起帧并消费了积压，即成功是**低概率但真实存在**的事件；本轮 4 次只是没抽到 | 需要更多样本 |
| **M-2** | `BIT(19)` 是 E1.5 期间 PCM 操作留下的**历史残留**，不是那次 resume 产生的；count 归零另有原因（例如某次未记录的写操作被消费） | 重启已清空 `0x200`，**本机无法回溯** |
| **M-3** | `CMD_FIFO_STATUS[12:8]` 的语义在本控制器上不等于"待处理命令条数"（例如只统计某类命令） | 需要连续观测同一负载下的 count 演化 |

**唯一能区分 M-1 与 M-2/M-3 的现有线索是驻留时间**：E2 那次 resume 前，设备已 suspended 约 **260 s**；本轮 4 次失败前，驻留只有 **3~5 s**。这条差异详见 §6。

---

## 6. 建议的下一步：驻留时间，不是一个新变量而是一个已存在的差异

本轮所有失败都在"短驻留"下发生，而历史上唯一一次疑似成功在"260 s 长驻留"下发生。这不是我人为引入的变量，是数据里本来就有的分叉。

**E3-A2 修正版（纯 sysfs、零 dump、可回退）**：

| 组 | 确认 `suspended` 后的驻留 | 轮次 | 判据 |
|---|---|---|---|
| A | 5 s（已有 4/4 失败基线） | — | 参照 |
| B | 30 s | 4 | `link failed` 是否 +4 |
| C | 120 s | 3 | 同上 |

- 每轮必须：`S0` 确认 `suspended` → 写入 `on` → `S1` 确认 `active` 且记录 `link failed` 增量 → `auto` → 轮询至 `suspended`，**以"确认进入 suspended"的时刻起算驻留**（不用 sleep 代替）。
- 只读 `dmesg | grep -c` 与 `runtime_status`，**不 dump**，因此不产生额外 resume、不产生 underflow。
- `overflow` 风险可控：每次 suspend 净 +1，当前 count ≈ 5，跑 7 轮后 ≈ 12，仍 < 16。

**判据**：
- 长驻留仍 0 成功 ⇒ M-1 被否，问题确定为"分支 B 在短驻留下必然失败"，回到 §4 的"前置状态差异"，届时才值得做代码级对照（分支 A/B 互切）；
- 长驻留出现成功 ⇒ 转入"电源域是否完全掉电"这一维，且能解释 E2，同时 A-4 的"帧从未真正恢复"要再次修正。

**仍然不做**：不改 IRQ 触发类型、不加固定延时、不补写 `qcom_swrm_init()`、不改 FIFO 配置、不改 DTS、不把 `write overflow` 与 `-22` 当同一故障。

---

## 7. 现场状态（供下一轮对比）

```
uptime            224 s 左右
control=auto  runtime_status=suspended  autosuspend_delay_ms=3000
write overflow    0
link failed       4
read FIFO underflow 4（全部由 dump 产生）
/proc/interrupts  TX(165)=8  RX(164)=2
0x014=0x08  0x30C=0x1400010f  0x004=0x03  0x100=0x36840c1  0x200=0x00  0x370=0x01
```

`/tmp/cold.txt`、`/tmp/cold.b64` 留在设备上。
