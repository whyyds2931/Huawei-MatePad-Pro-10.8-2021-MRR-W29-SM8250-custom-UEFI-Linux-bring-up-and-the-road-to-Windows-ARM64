# v74-D / E3-A 补充审计：`qcom_swrm_runtime_resume()` → TX Macro MCLK 完整调用链

- 审计对象：`qcom_swrm_runtime_resume()` 起帧段所依赖的时钟链、电源链与顺序保证
- 源码树：`/h/matepad-linux/linux`（v73b 同源，未改一行）
- 方式：**纯源码只读**，本轮唯一一次设备操作为 `dmesg`/sysfs 读取
- 关联：`docs/v74d-e3a-frame-gen-irq.md`（E3-0 + E3-A 实测）、`docs/v74c-e2-register-read.md`（寄存器基线）

---

## 0. 摘要

1. **顺序是有保证的，但保证来自一个隐式的、脆弱的机制**：`clk_prepare_enable(ctrl->hclk)` 内部会先 `pm_runtime_resume_and_get(txmacro)`，等 `tx_macro_runtime_resume()` 全部跑完，才执行 macro 侧的 `swclk_gate_enable()`。所以"Macro 未恢复就写 SWR 寄存器"这个担心**在本板不成立**。
2. 但这个保证**不来自 DTS**：`txmacro` 与 `swr2` **都没有 `power-domains`**，也**都没有 `resets`**。`lpass_macro_pds_init()` 因为没有 `power-domains` 直接 `return NULL`；`reset_control_reset(audio_cgcr)` 因为没拿不到 reset 而**是个空操作**。整条依赖只剩 clk 框架一层。
3. **整条链上没有任何一处"等时钟稳定"**。MCLK 使能 → SWR 时钟使能 → 总线启动脉冲 → 帧发生器，全程微秒级背靠背。唯一的 100 µs 等待在**脉冲之后**，唯一的 50 ms 等待是**轮询**。延时在错误的一侧。
4. **MCLK 使能本身没有失败**：`unable to prepare mclk` / `failed to enable mclk` / `AFE set params failed` / `DSP returned error` 在 dmesg 中 **0 条**。所以"时钟使能调用失败"这条可以排除；若问题在 MCLK，只能是**使能成功但尚未稳定**。
5. **一处必须撤回**：我上一轮说"suspend 路径不发命令"。源码显示 `swrm_runtime_suspend()` → `sdw_bus_clk_stop()` → **每次必发一条 `CLK_STP_NOW` 广播**（`bus.c:1162`）。E3-A 的"0 次 overflow"不能证明没发，只能用"深度 16、12 轮写不到 16"解释。详见 §5。

---

## 1. 完整调用链

### 1.1 分层

```
swrm_runtime_resume()                                   drivers/soundwire/qcom.c:1704
 │
 ├─[1] clk_prepare_enable(ctrl->hclk)                   qcom.c:1714   返回值未检查
 │      │
 │      └─ clk 核心：clk_core_prepare()
 │            │
 │            ├─ clk_pm_runtime_get(core)               drivers/clk/clk.c:121
 │            │     └─ pm_runtime_resume_and_get(txmacro)   ← 同步，会失败返回
 │            │           └─ tx_macro_runtime_resume()  lpass-tx-macro.c:2416
 │            │                 ├─ clk_prepare_enable(tx->mclk)  → 见 1.2（ADSP 往返）
 │            │                 ├─ clk_prepare_enable(tx->npl)   → 见 1.2（ADSP 往返）
 │            │                 ├─ clk_prepare_enable(tx->fsgen) → vamacro
 │            │                 ├─ regcache_cache_only(regmap, false)
 │            │                 └─ regcache_sync(regmap)         ← 全量刷写 macro 寄存器
 │            │
 │            └─ core->ops->prepare() = swclk_gate_enable()   lpass-tx-macro.c:2146
 │                  ├─ clk_prepare_enable(tx->mclk)      ← 引用计数 +1，硬件上已是开的
 │                  ├─ tx_macro_mclk_enable(tx, true)    lpass-tx-macro.c:613
 │                  │     ├─ write FREQ_MCLK = 9.6MHz 选择
 │                  │     ├─ write MCLK_CONTROL.MCLK_EN = 1
 │                  │     ├─ write FS_CNT_CONTROL.FS_CNT_EN = 1
 │                  │     └─ regcache_mark_dirty + regcache_sync   ← 第二次全量刷写
 │                  └─ write SWR_CONTROL.SWR_CLK_EN = 1   ← 这才是 SoundWire 时钟
 │
 ├─[2] reset_control_reset(ctrl->audio_cgcr)           qcom.c:1733   NULL → 空操作（本板）
 ├─[3] write MCP_BUS_CTRL = BIT(1)                      qcom.c:1744   自清启动脉冲
 ├─[4] write INTERRUPT_CLEAR / MASK / CPU_EN            qcom.c:1746-1755
 ├─[5] usleep_range(100, 105)                           qcom.c:1757   ← 唯一的"等待"，在脉冲之后
 └─[6] swrm_wait_for_frame_gen_enabled()                qcom.c:1758 / :860
          └─ 读 0x014 BIT(0) ×100 次，间隔 500 µs（≈50 ms）
                └─ 失败仅 dev_err("link failed to connect")，函数恒 return 0
```

### 1.2 `hclk` 到底是什么

`ctrl->hclk = devm_clk_get(dev, "iface")`（`qcom.c:1585`），DTS 里 `swr2 { clocks = <&txmacro>; clock-names = "iface"; }`（`sm8250.dtsi:2775-2776`）。

所以 `hclk` **名字叫 hclk，实际是 TX Macro 导出的 MCLK 门控时钟**：

- `txmacro` 节点 `#clock-cells = <0>`、`clock-output-names = "mclk"`（`sm8250.dtsi:2761-2762`）
- 由 `tx_macro_register_mclk_output()` 注册（`lpass-tx-macro.c:2203`），时钟名 `lpass-tx-mclk`
- 父时钟：有 `npl` 就用 npl，否则用 mclk（`:2210-2213`）；`recalc_rate = parent_rate / 2`（`:2184-2188`）
- ops = `swclk_gate_ops`，**enable 绑在 `.prepare` 上，没有 `.enable`**（`:2195-2201`）

### 1.3 MCLK 的真实来源：一次阻塞的 ADSP 往返

```
swclk_gate_enable() / tx_macro_runtime_resume()
   └─ clk_prepare_enable(tx->mclk)
        └─ clk_q6dsp_prepare()                    sound/soc/qcom/qdsp6/q6dsp-lpass-clocks.c:36
             └─ lpass_set_clk() = q6afe_set_lpass_clock()      q6afe.c:1198
                  └─ q6afe_set_param(AFE_PARAM_ID_CLOCK_SET)   q6afe.c:1075
                       └─ afe_apr_send_pkt()                   q6afe.c:1031
                            └─ apr_send_pkt() → apr_send_pkt()
                            └─ wait_event_timeout(result->opcode == rsp_opcode, 100 ms)   q6afe.c:1057
```

**这是同步的**：APR 包发到 ADSP，然后阻塞等应答（`TIMEOUT_MS = 100`，`q6afe.c:134`）。返回 0 表示 ADSP 已确认时钟配置写入。

⇒ 这一点很重要：`LPASS_CLK_ID_TX_CORE_MCLK` 与 `TX_CORE_NPL_MCLK` 都登记在 `q6afe_clks[]` 里（`q6afe-clocks.c:78-79`），**它们是 ADSP 侧的时钟，不是 macro 内部的 PLL**。所以"Macro 内部 PLL 锁定时间"这个方向基本不成立；真正的"稳定"指的是 **ADSP 配置完成 → 时钟真正出现在 macro 输入脚** 这段不可观测的传播时间。

---

## 2. 六个审计问题的逐条回答

| 问题 | 答案 | 依据 |
|---|---|---|
| `clk_prepare_enable()` 实际启用哪些时钟？是否含父时钟及 PLL？ | 只启用 **一个**：`lpass-tx-mclk`（`hclk`/"iface"）。它没有中间分频器链，父时钟是 `npl`。真正被拉起来的是 macro 自己的 `mclk`/`npl`/`fsgen`——而这三个是 `tx_macro_runtime_resume()` 先拉起的，`swclk_gate_enable` 里的 `clk_prepare_enable(tx->mclk)` 只是**引用计数 +1**（硬件动作已在前面做完）。**没有 PLL 概念**，源头是 ADSP 的 LPASS 时钟。 | `qcom.c:1585`；`lpass-tx-macro.c:2146-2164`、`:2416-2442`；`q6afe-clocks.c:78-79` |
| MCLK provider 的 enable/prepare 是否有稳定性等待？ | **没有。** `clk_q6dsp_prepare()` 只是把参数包发给 ADSP 并等应答；宏侧 `tx_macro_mclk_enable()` 只写三个控制位，然后是 `regcache_mark_dirty` + `regcache_sync`，**没有任何 `usleep`/`readl` 确认/锁定位轮询**。 | `q6dsp-lpass-clocks.c:36-43`；`q6afe.c:1057`；`lpass-tx-macro.c:613-648` |
| TX Macro 在 master resume 前是否已经恢复？ | **是，且是同步嵌套。** `clk_pm_runtime_get()` 用的是 `pm_runtime_resume_and_get()`（同步、可失败），且 `rpm_enabled` 在 clk 注册时由 `pm_runtime_enabled(dev)` 决定。probe 里 `pm_runtime_enable()`（`:2365`）**早于** `tx_macro_register_mkl_output()`（`:2367`）→ `rpm_enabled = true` → 恢复真实发生。 | `clk.c:121-127`、`:207-212`；`lpass-tx-macro.c:2364-2367` |
| `MCP_BUS_CTRL` 启动脉冲的硬件定义？写入时是否要求特定时钟条件？ | 源码只有 `#define SWRM_MCP_BUS_CTRL 0x1044` / `SWRM_MCP_BUS_CLK_START BIT(1)`（`qcom.c:96-97`）。**没有任何注释或校验描述时序要求。** 自清已由实测确认（E2 读回 `0x1044 = 0`）。"要求 SWR 时钟先稳"是硬件手册层面的事，驱动里**没有任何表达**。 | `qcom.c:96-97`；`docs/v74c-e2-register-read.md` |
| 帧发生器轮询位是否可能因时钟未稳而一直为 0？ | **可能，且无法从位本身区分"时钟没稳"与"脉冲没被接受"。** 判据是 `0x014` BIT(0)，纯读，无副作用，但语义只有"帧发生器在跑 / 不在跑"。 | `qcom.c:860-878` |
| master 与 TX Macro 之间是否存在明确 PM 依赖？ | **没有显式依赖。** `swr2` 无 `power-domains`、无 `resets`（`sm8250.dtsi:2767-2793`）；`txmacro` 也无 `power-domains`、无 `resets`（`:2746-2764`）。`lpass_macro_pds_init()` 因缺 `power-domains` 直接返回 NULL（`lpass-macro-common.c:22-23`）⇒ **这两个节点从不参与 macro/dcodec vote**。顺序完全靠 clk 框架那层隐式机制。 | 同左 |

---

## 3. 顺序保证从哪里来：一个脆弱的不变量

这是本轮最值得记录的一条。

`swclk_gate_enable()` 里三次 `regmap` 写，要求 macro 的 regmap **不能处于 cache-only**。它能成立，只因为：

```
clk_core_prepare(core)
    ├─ clk_pm_runtime_get(core)          → pm_runtime_resume_and_get(txmacro)
    │       └─ tx_macro_runtime_resume() → regcache_cache_only(false) + regcache_sync
    └─ core->ops->prepare()              → swclk_gate_enable() 的 regmap 写
```

三处依赖，全是隐式的：

1. `rpm_enabled` 只在 **clk 注册那一刻** 检查 `pm_runtime_enabled(dev)`（`clk.c:211`）。若哪天有人把 `tx_macro_register_mclk_output()` 挪到 `pm_runtime_enable()` 之前，`rpm_enabled` 就变 false，`clk_pm_runtime_get` 直接 `return 0` 什么都不做 —— **macro 不会被唤醒，`swclk_gate_enable` 的写全部进 cache，硬件上 SWR 时钟永远不开，而日志里一句错误都没有**。当前顺序是对的（2365 → 2367），但这属于"靠行号顺序维持的正确性"。
2. `pm_runtime_resume_and_get` 失败时 `clk_core_prepare` 返回错误，而 `qcom.c:1714` **没检查返回值**。失败会被完全吞掉，后面照样发启动脉冲。
3. DTS 里没有任何 `power-domains` 兜底。**若 clk 框架这层失效，没有任何第二道保险。**

本轮已排除它实际发生：`unable to prepare mclk` / `failed to enable mclk` / `AFE set params failed` / `DSP returned error` / `packet not transmitted` 在 dmesg 里合计 **0 条**。所以链是通的，只是"通"不代表"稳"。

---

## 4. 时间账：延时在错误的一侧

把 `[1]` 到 `[6]` 的时间摊开：

| 步骤 | 是否有等待 | 备注 |
|---|---|---|
| `pm_runtime_resume_and_get(txmacro)` | 有，但不可控 | ADSP 往返 ×2（mclk、npl），每次最长 100 ms 超时；正常情况 ms 级 |
| `regcache_sync`（macro 第 1 次） | 无 | 全量寄存器刷写 |
| `swclk_gate_enable` | 无 | 三个控制位 + `regcache_sync`（第 2 次）+ SWR_CLK_EN，全背靠背 |
| **write `MCP_BUS_CTRL`** | — | **到这里为止，从"SWR 时钟使能"到"发启动脉冲"的间隔是微秒级** |
| `usleep_range(100, 105)` | 有 | **在脉冲之后**，对"脉冲是否被接受"没有任何帮助 |
| `swrm_wait_for_frame_gen_enabled()` | 有，50 ms | **纯轮询读取，不能补发脉冲** |

⇒ **结论一句话：代码在"发出启动请求"之后等了 50 ms，却在"准备好时钟"之后一微秒都没等。** 如果硬件要求 SWR 时钟先稳定若干个周期再接受启动请求，那么这 7/12 的失败就是必然的，且 50 ms 轮询救不回来——因为请求早就被丢弃了。

但这里必须留一个口子：`log` 显示失败时轮询确实跑满了 100 次（失败日志稳定在 S0+65~72 ms，其中约 50 ms 是轮询），**若请求只是"迟到"而非"丢弃"，硬件状态有可能在 50 ms 之后才变**。这两种情况本轮数据**无法区分**，见 §6。

---

## 5. 一处必须撤回的结论，以及随之而来的新问题

### 5.1 撤回："suspend 路径不发命令"

我上一轮根据"12 次 autosuspend，`write overflow` 与 TX IRQ 增量全为 0"推断 suspend 不发命令。**源码否掉它**：

```
swrm_runtime_suspend()                       qcom.c:1770
  ├─ swrm_wait_for_wr_fifo_done(ctrl)        qcom.c:1774   返回值丢弃
  ├─ if (!ctrl->clock_stop_not_supported)    qcom.c:1775   ← 本板为 true，进
  │    ├─ sdw_bus_prep_clk_stop()            qcom.c:1782
  │    └─ sdw_bus_clk_stop()                 qcom.c:1785
  │         └─ sdw_bwrite_no_pm(BROADCAST, SDW_SCP_CTRL, CLK_STP_NOW)   bus.c:1162
  └─ clk_disable_unprepare(ctrl->hclk)       qcom.c:1798
```

**每次 suspend 必发一条广播命令。** 那为什么 12 次都没有 `write overflow`？

因为 `swrm_wait_for_wr_fifo_avail()`（`qcom.c:455-479`）检查的是**"有没有空位"**，不是"能不能排空"：

- FIFO 空 ⇒ 首读 `count = 0` ⇒ 立即返回 true（`qcom.c:473-474`）
- 深度 16（E2 实测）⇒ 要连续塞满 16 条才会报错
- 12 轮 suspend = 最多 12 条残留 **< 16**

⇒ **0 次 overflow 与"帧发生器一直没起来、FIFO 一直在积累"完全兼容。** 我上一轮把这两件事混为一谈了。

### 5.2 那为什么 suspend 期也没有中断？

因为广播**没有应答**。`sdw_bus_clk_stop()` 之后 `wait_for_completion_timeout(&ctrl->broadcast, 100 ms)`（`qcom.c:516`），而 `complete(&ctrl->broadcast)` 只在中断处理里发；`sdw_bus_prep_clk_stop()` 会跳过 `status != ATTACHED` 的 slave（`bus.c:1073-1075`），未挂接的 slave 对广播"ignore"。没有应答 → 100 ms 超时 → `SDW_CMD_IGNORED` → `-ENODATA` → 被 `bus.c:1165` 与 `qcom.c:1785` 两处 `ret != -ENODATA` 白名单吞掉，**日志一条都没有**。

这条 100 ms 也留下了可测的痕迹：`autosuspend_delay=3000`，实测 S2→suspended 约 3.1 s，多出来的那 ~100 ms 正好对得上。

### 5.3 由此产生的可检验预测

> **【E3-A3 已实测，本预测被否】** 12 轮 active 窗口采样结果为 **13→14→15→16 饱和**，与失败次数无关；OK 轮与 FAIL 轮读到同一个值。详见 `docs/v74d-e3a3-fifo-active-sample.md`。下面三条判据保留作方法论记录，实际结论以 E3-A3 为准——错在把「FIFO 占用」当成了「失败累计计数」。

若 §5.1 的推理成立，则**现在设备上的 `0x30C`（`CMD_FIFO_STATUS[12:8]`）应当 ≈ 7**（E3-A 中帧发生器失败的轮次数），而不是 0。

- 读到 ≈7 ⇒ "帧发生器失败后一直没起来，命令全部淤在 FIFO" 成立，H-8 的"脉冲丢失"分支胜出；
- 读到 0 或很小 ⇒ 帧发生器最终起来了、FIFO 被消费，H-8 转向"生效延迟 > 50 ms"分支；
- 读到 16 ⇒ FIFO 已满，下一个写命令就会报 overflow。

**这是一个寄存器读，需要和 E2 同级别的授权。** 它比再跑十轮 resume 的信息量大得多，成本只有一次 dump。

---

## 6. 对 H-8 的重新表述（按你的措辞收窄）

> **H-8（修订）**：`qcom_swrm_runtime_resume()` 的起帧过程存在时序竞争。从 SWR 时钟使能到 `MCP_BUS_CTRL` 启动脉冲之间**不存在任何稳定等待**，且该脉冲为自清单次写；失败后代码只有 50 ms 只读轮询，无法重试。MCLK 未稳是**候选原因之一**，但当前数据不能把它与"脉冲被接受、只是生效慢"区分开。

明确**不能**从现有证据推出的三件事（与你的判断一致）：

1. 不能说 MCLK 在脉冲时刻尚未稳定——`clk_prepare_enable` 返回只证明 ADSP 已应答 + 寄存器已写；
2. 不能说 MCLK/PLL 在 suspend 期间掉电——恰恰相反，ADSP 侧时钟**确实**在 suspend 里被关掉（`tx_macro_runtime_suspend` 逐个 `clk_disable_unprepare`），但"关掉"与"恢复慢"是两回事；
3. 不能说加一个固定延时就能修好。

---

## 7. 对 E3-A2 的影响

你的修正我接受：`autosuspend_delay_ms` 与真实驻留时间是两件事，我原方案确实测不到想测的东西。审计之后，E3-A2 的定位也应该跟着变：

- 因为 §4 已确认**每次 resume 内部的时序是固定的**（微秒级，与驻留时间无关），所以改变驻留时间**不能**检验"脉冲前该不该等"。它检验的是**硬件冷热状态**这一维：ADSP 是否回收了时钟、macro 是否掉了电源、模拟偏置是否放电。
- 因此 E3-A2 应当与 §5.3 的寄存器读**分开做、先做寄存器读**：寄存器读回答"失败是永久还是延迟"，E3-A2 回答"驻留时长是否影响成功率"。前者决定修法方向，后者决定要不要在 resume 里补一次 init。

建议顺序：

1. **E3-A3（新增，最小）**：一次 `0x30C` + `0x014` + `0x1044` 的只读 dump（同 E2 协议：先 `control=on` 钉住、读完复原）。判据见 §5.3。
2. **E3-A2（修订版）**：驻留 0.5 / 4 / 15 s 各 5 轮，每轮以"确认进入 suspended 的时刻"为计时起点，记录实际驻留时长，不满足 `suspended→active→suspended` 的轮次不计。
3. 两者都做完再谈 E3-B（诊断内核）。

---

## 8. 本轮明确没做的事

- 没有改任何一行代码、DTS、构建配置，没有刷机
- 没有写任何寄存器（`0x100`/`0x30C`/`0x004` 都是 E2 的旧读数，本轮未重读）
- 没有改 IRQ 触发类型、没有加延时、没有在 resume 里补 `qcom_swrm_init()`
- 设备现场：`control=auto`、`runtime_status=suspended`、`write overflow` 计数 15、mixer control = 1
