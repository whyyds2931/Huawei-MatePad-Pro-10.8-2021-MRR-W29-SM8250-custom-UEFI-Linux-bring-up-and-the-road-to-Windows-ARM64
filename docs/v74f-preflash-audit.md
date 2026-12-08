# v74f 刷机前审计（T-1 / 1 ms hclk settle）

日期 2026-11-17 · 只读审计 · 未改源码、未重编、未连设备、未刷机

对象：
1. `clk_prepare_enable(ctrl->hclk)` 的返回语义与历史失败证据
2. `tools/v74f/t1-8cycles.sh` 的验证能力
3. 补丁相对 v73b 的差异闭合性

---

## 1. clk_prepare_enable(ctrl->hclk)

### 1.1 语义（已证实）

`include/linux/clk.h:1165`：

```c
static inline int clk_prepare_enable(struct clk *clk)
{
        ret = clk_prepare(clk);
        if (ret)
                return ret;          /* enable 根本不会被调用 */
        ret = clk_enable(clk);
        if (ret)
                clk_unprepare(clk);  /* enable 失败会回滚 prepare */
        return ret;
}
```

返回负值有两种成因，且两者都**不会**让驱动侧产生任何日志。

本驱动 3 处调用全部丢弃返回值：

| 行 | 位置 | 返回值 |
|---|---|---|
| 723 | `qcom_swrm_init` 入口 | 丢弃 |
| 1591 | `qcom_swrm_probe` | 丢弃 |
| 1714 | `swrm_runtime_resume`（本次补丁点） | 丢弃 |

### 1.2 hclk 的失败面（已证实，仅两条）

`hclk = devm_clk_get(dev, "iface")`（:1585）→ DTS `sw8900/swr2` 的
`clocks = <&txmacro>; clock-names = "iface";`（sm8250.dtsi:2774）→ `lpass-tx-mclk`，
ops 只有 `.prepare = swclk_gate_enable`（lpass-tx-macro.c:2196）。

失败只能来自 prepare 阶段：

- **路径 a**：`clk_core_prepare`（clk.c:1110）在 `prepare_count == 0` 时先
  `clk_pm_runtime_get(core)` → `pm_runtime_resume_and_get(txmacro)`（clk.c:121）。
  txmacro 恢复失败 → `tx_macro_runtime_resume`(lpass-tx-macro.c:2416) 打印
  `unable to prepare mclk` / `unable to prepare npl` / `unable to prepare fsgen` 后返回错误。
- **路径 b**：`swclk_gate_enable`(2146) 内 `clk_prepare_enable(tx->mclk)` 失败 →
  打印 `failed to enable mclk`。

`.enable` 一侧不可能失败：`swclk_gate_ops` 没有 `.enable` 成员，`clk_core_enable`
走到空实现返回 0。所以"返回值非 0" ⇔ "prepare 失败" ⇔ "上述四条打印之一出现过"。

### 1.3 历史证据（已证实：零条）

| 检索串 | logs/ + docs/ 全量 | 结论 |
|---|---|---|
| `unable to prepare mclk/npl/fsgen` | 0 | 从未出现 |
| `failed to enable mclk` | 0 | 从未出现 |
| `AFE failed to vote`（v74d dmesg 1016 行） | 0 | 当前内核 0 条 |
| 同上（v70 全量 dmesg） | 20+ 条，4.32–67.6 s | 0015 vote 修复**之前**的旧失败 |
| `packet not transmitted` / `AFE set params failed` | 0 | 无 APR 发送失败 |

`v74d-resume-clk-chain-audit.md` 已记过同一结论，本次复核一致。

**旁证**：E2 与 E3-A3 的失败快照里 `0x004=0x03`、`0x100=0x036840C1`、
`0x200=0x80080020` 均能读出合理值，`0x30C` 的 count 还在增长——说明那些"起帧失败"
的时刻寄存器域是带电可访问的，prepare 并未失败。

### 1.4 小结

- 返回值语义：两级，prepare 失败则 pulse 会在**未使能时钟的域**上被写出，且驱动侧无任何日志。
- 历史失败证据：**没有**。自 0015 vote 修复以来，这条链在 12 次 resume 中零失败记录。
- 因此"T-1 的失败被一次静默的 prepare 失败污染"这一可能性存在，但没有任何数据支持；
  一旦真发生，也无法从 dmesg 分辨——这是本次实验**固有的**盲点，不是补丁引入的。

---

## 2. tools/v74f/t1-8cycles.sh

### 2.1 已证实正确的部分

| 检查项 | 结论 | 依据 |
|---|---|---|
| 每轮前确实处于 suspended | 是 | `wait_st` 断言 `runtime_status == suspended`，150×0.2 s |
| `echo on` 确实触发一次同步 resume | 是 | `control_store`→`pm_runtime_forbid`→`rpm_resume`（sysfs.c / runtime.c），在 write 内完成，返回后日志已落盘 |
| 本轮增量计算 | 正确 | `L0` 在 `echo on` 前取，`L1` 在返回后取；`dev_err` 在 resume 内同步打印 |
| 是否累计误判 | 否 | 每轮重取 `L0`，`dLF=L1-L0` 是本轮增量；打印里的 `lf L0 -> L1` 是绝对值，标签清楚 |
| 首次失败即停 | 是 | `exit 1` 在进入下一轮之前，且已先 `echo auto` 恢复 |
| 额外 PM 观测 | 无 | 只读 sysfs 属性、`/proc/uptime`、`dmesg`；无寄存器 dump、无 `clk_summary`、无 PCM/mixer |
| `sleep 0.2` 在本设备可用 | 是 | `logs/v74e-a2.log` 8 轮 16 条记录、0 次 `SKIP` |

### 2.2 潜在问题

**P1（唯一的假通过通道）** `st=$(cat runtime_status)` 只记录不断言。若某轮
`rpm_resume` 真的失败，`runtime_status` 会变成 `error`，但 dLF 仍为 0，被计为 pass。
8 轮里若混入这种轮次，`RESULT=PASS` 会高估。概率极低（要求 resume 硬失败且不打印）。

**P2（旋转会导致假 FAIL，但不可达）** `CONFIG_LOG_BUF_SHIFT=17` = 128 KiB，
按 v74d 实测 75.1 B/行约 1745 行容量；v74d 长会话 dmesg 只有 1016 行（58%）。
成功的轮次**不产生** dmesg 行，失败 1 行，overflow 1 行 → 8 轮增量上界约 16 行。
本实验内不可能旋转。若真旋转，表现为 `L1 < L0` → 负数 dLF → 报 FAIL，
方向保守（不会假通过），但会白烧掉唯一一次实验。脚本未检 `printk messages dropped`。

**P3（不影响结论）** FAIL 分支 `echo auto` 后立即退出，未等回到 suspended；
其后可能还有一次未计入的上电/掉电，END 行的 `lf` 不是最终值。

**P4（判据单向）** 只认 `link failed to connect`。`bus failed to exit clock stop`、
`write overflow`（`ov()` 只在首尾各取一次，不逐轮）都不在判据内。若故障换了签名，
8/8 PASS 仍成立。

**P5（统计强度）** 基线 58%，8/8 在 p=0.58 下概率 1.3%，方向性成立；
但若真实成功率是 85%，8/8 仍有 27% 概率。PASS 只能说明"失败率显著下降"，
不能证明机制就是时钟未稳定。

---

## 3. 补丁相对 v73b 的差异

### 3.1 源码级（已证实）

- WSL 编译树 `git diff -- drivers/soundwire/qcom.c` = **+10 / -0**，
  与 `0018-...patch` 逐字节相同（`cmp` 通过）。
- 10 行构成：1 行代码 `usleep_range(1000, 1100);` + 8 行注释 + 1 行空行。
  注释与空行不参与代码生成 → **编译产物层面唯一差异就是这一个调用**。
- 位置：`clk@1714 < settle@1724 < pulse@1754`（构建时断言）且反汇编已确认
  延时在 `clk_prepare` / `clk_enable` 都返回之后、`clock_stop_not_supported` 分叉之前。

### 3.2 其余文件（已证实未被改动）

| 文件 | 状态 |
|---|---|
| `net/qrtr/smd.c` | 差异段与 `out/candidate-v73b-mrr-kona/v73b-source.diff` 逐字节相同 |
| `sound/soc/qcom/mrr-kona.c` | sha256 `a9b7d02a…3e68`，与 v73b 一致 |
| `sound/soc/qcom/Kconfig` `Makefile` | +10/0、+2/0，与 v73b 相同 |
| `kernel.config` | 与 v73b **逐字节相同**（`cmp`） |
| 参考树 `H:\...\linux\drivers\soundwire\qcom.c` | 干净，md5 `49876c1e…`（未被污染） |

这一条值得单独记：脚本开头的"基线规范化"确实把 smd.c 退回 0017 基线（`SHOTS=1`、
拆掉 guard），但随后又按 v73b 的原步骤重放了 `SHOTS=0` 与 guard，最终差异段与
v73b 存档完全一致。**没有发生"QRTR HELLO 意外复活"的回退**。

### 3.3 产物

| 项 | 值 |
|---|---|
| `Image-mrr-w29` | `837e0019…68c7`，55,087,616 B（与 v73b 同尺寸） |
| `Image-mrr-w29.gz` | `576cc8c0…238f`，解压后 sha256 == Image |
| FIT kernel | 就是该 gz（`DUALBOOT-MANIFEST` 一致） |
| `dtb` | `8abdbd8f…4906`，v71-pd 原件 |
| `recovery-mrr-w29.img` | `3b670d5b…ef2b` |
| `recovery_vbmeta` | `fa71290a…0d58`（与 v73b 相同，符合预期） |

### 3.4 差异里两处非功能性事实

- 延时位于分支之前，分支 A（`clock_stop_not_supported == true`，本板不执行）也会多等 1 ms。
- 补丁注释把"脉冲被静默丢弃"写成既定事实，而这仍是**待验证假设**；若实验失败，
  注释会误导后来者。属文档措辞问题，不影响代码。

---

## 4. 结论

**允许进入刷机验证。**

三条审计目标全部闭合：返回值语义明确且无历史失败证据；验收脚本的计数、停止、
观测面三项正确，缺陷只有一个低概率假通过通道和一个不可达的旋转风险；
补丁在编译产物层面严格只等于一个 `usleep_range(1000, 1100)`。

执行时必须遵守的既有约定（非新增功能）：

1. 8 轮在同一启动内连续跑完，中途不做任何 dump / `clk_summary` / PCM。
2. 任一轮出现 `link failed` 增量 ≠ 0，立即停手，不再改代码。
3. PASS 只当作"时序假设未被否证"，不当作根因确认。
4. 回滚件 `out/dualboot-mrr-w29-v73b/` 已就位。
