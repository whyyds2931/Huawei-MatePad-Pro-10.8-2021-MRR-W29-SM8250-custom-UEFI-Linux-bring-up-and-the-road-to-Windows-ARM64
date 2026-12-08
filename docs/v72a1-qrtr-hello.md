# v72a1：QRTR 一次性 HELLO（补丁审计 + 构建记录）

日期：2026-11-16 21:0x
状态：**已构建，未刷机**
基线：v70 内核（7.2.0 @ 71f4068cb + 持久补丁 + 0015）／DTB = v57 原样

---

## 1. 这个版本要证伪/证实什么

只回答一个问题：**AP 主动发一次 HELLO 之后，华为 ADSP 会不会应答。**

- 会应答 → 主线与厂商 QRTR 的启动握手确实存在角色不匹配（H1 成立）；
- 完全不应答（IRQ 不动、连 intent 请求都不回）→ 问题在 ADSP 应用层（H2）。

不承担任何"修好音频"的期待：即使成功，后面还有 ServReg → PDR UP → AFE vote → LPASS pinctrl → QUP ICC → SoundWire → WCD938x → AW88262。

---

## 2. 上游历史核实（按你的提示逐条确认）

| 项 | 核实结果 |
|---|---|
| 原始提交 | `544d85de4dc2` "net: qrtr: Send HELLO message on endpoint register" |
| 回退提交 | 2026-09-18，Thorsten Leemhuis 提交 `[PATCH net] Revert ...`，目标是 7.3-rc4 |
| 回退原因 | "causes suspend and resume problems for numerous people"，报告者含 Daniel J Blueman、Takashi Iwai、Vlastimil Babka、Jeff Johnson |
| 回退规模 | `net/qrtr/af_qrtr.c 66 −`、`net/qrtr/ns.c 35 +`，即整块撤掉 |
| 被撤掉的关键机制 | ① `hello_sent` 状态 + **非 HELLO 报文一律 `-EAGAIN` 门控**；② HELLO 失败后 **100 ms 延迟重试**；③ 每节点 `say_hello` delayed work；④ ns 侧 `qrtr_endpoint_hello()` 重整 |
| 后续修补尝试 | 2026-10-19 Igor Opaniuk：门控期间把控制报文排队（`tx_backlog` 上限 64）；2026-10-29 Joonhoe Kim v3：HELLO 发出后重放远端 HELLO 以便重新 announce |
| 结论 | 这两份后续补丁说明：**"发 HELLO"这件事本身不是问题，配套的门控与重试才是**。所以本候选只取"发一次" |

顺带记录一条对我们高度相关的现场信息（来自 10-19 的补丁说明）：*"A freshly booted remoteproc hits this every time: its glink channel has no rx intent yet, so our HELLO fails once."* —— 这解释了为什么 v72a1 必须**能读到发送失败**，而不能只看"函数被调用过"。

---

## 3. 补丁内容

`patches/diag/0016-qrtr-hello-on-register-DIAG.patch`，**85 行新增、0 行删除、3 个文件**：

| 文件 | 改动 |
|---|---|
| `net/qrtr/af_qrtr.c` | 新增 `qrtr_endpoint_send_hello()`：构造一个 `QRTR_TYPE_HELLO` 控制报文，打印 `node/src/dst/len`，交给 `qrtr_node_enqueue()`，再打印其返回值 |
| `net/qrtr/smd.c` | ① `struct qrtr_smd_dev` 增加 `delayed_work`；② probe 成功后 **3 秒**排一次；③ `ep->xmit()` 内打印 `len` 与 `rc`（前 16 个包）；④ remove 时 `cancel_delayed_work_sync()` |
| `net/qrtr/qrtr.h` | 原型声明 |

为什么是 3 秒延时而不是 probe 内同步发送：`__qcom_glink_send()` 在没有远端 rx intent 时会走 `qcom_glink_request_intent()`，那里 `wait_event_timeout(..., 10 * HZ)` —— 同步发送最坏会把 probe 卡 10 秒，既拖慢启动又掩盖时序。延时发送保留"只发一次"的语义，同时让失败可见。

---

## 4. 审计：确认没有改变 QRTR 的全局发送策略

构建脚本把这些做成了**硬性断言**，不满足就拒绝出包：

| 断言 | 结果 |
|---|---|
| `net/qrtr` diff 删除行数 = 0 | 通过（`grep -c '^-[^-]'` = 0） |
| 只改动 3 个文件 | 通过 |
| 不出现 `hello_sent` / `tx_backlog` / `QRTR_TX_BACKLOG_MAX` | 通过 |
| `af_qrtr.c` 不出现 `say_hello` / `qrtr_hello_work` | 通过 |
| `smd.c` 不出现 `msecs_to_jiffies`（即无重试） | 通过 |
| `qrtr_node_enqueue()` / `qrtr_sendmsg()` / `ns.c` | **一行未动** |
| 音频树仍是 v70 状态（`afe->vote_result` 存在） | 通过 |

也就是说：这个补丁**没有门控、没有重试、没有状态机**，唯一的副作用是 3 秒后多发一个 20 字节控制报文，以及前 16 个 TX 包各一行 `pr_info`。若实验失败，回退只需丢掉这个补丁，不影响任何既有行为。

---

## 5. 三个观测点（串口上按序出现）

```
① qrtr: HELLO enqueue node=-1 src=1/0 dst=-1/0 len=20
② qrtr-smd: xmit len=20 rc=0
③ qrtr: HELLO xmit returned 0
   qrtr-smd: one-shot HELLO done, rc=0
```

- ① 证明报文构造好了，`node=-1` 表示端点仍是 AUTO，`dst=-1` 表示控制报文里带的是广播节点号；
- ② 打印在 `ep->xmit()` **内部**，证明帧真的交到了传输层，并给出返回值；
- ③ 是端到端返回值汇总，便于和 ② 对照（若 ② 有 `rc`、③ 却是别的值，说明 enqueue 之后还有差异）。

刷机后另外要取的两项：`grep glink-smem /proc/interrupts` 的计数变化，以及重跑 `tools/qrtr-probe` 的输出。

---

## 6. 判读表（比上一轮多一档）

| 观测 | 解释 | 下一步 |
|---|---|---|
| ① ② ③ 都正常 + glink IRQ 增长 + 探针出现 `0x40` 服务 | ADSP 应答了 HELLO（H1 成立） | 进 a2/b：先对齐节点地址语义，再上 PD |
| ① ② ③ 都正常 + IRQ **不动** | 帧离开 AP，远端仍沉默 | 排除 GLINK TX 本身（②的 rc=0 已证）；H2 概率上升 |
| ② `rc=-ETIMEDOUT` + dmesg `intent request timed out` | ADSP 连 rx intent 请求都不回 | 强指向 H2：ADSP 应用层未运行 |
| ② `rc=-ENODEV` | 端点已注销 | 查 IPCRTR 通道是否被重开/关闭 |
| IRQ 增长但节点没建立 | 收到报文但解包失败 | 取回帧内容查版本/长度（需要 FTRACE 版或加打印） |
| 出现 RCU stall / 卡屏 | 与 v70 结论矛盾 | 先查启动回归，回滚 v61 |

注意：IRQ 增长**只说明有报文进来**，不等于 HELLO 得到语义层应答；要看探针里是否真的出现远端 nameserver。

---

## 7. a2 的前提（你的要求，先记下来不实现）

`net-id=2` 不能只是"把 AUTO 换成 2"。a2 必须让下面 5 处地址语义同时自洽，否则会出现"节点建了、服务发现仍然失败"：

1. **本地 AP 节点号**：主线 `qrtr_local_nid = 1`（写死），厂商是否相同需确认；
2. **远端 ADSP 节点号**：厂商 DT `qcom,net-id = <2>` 是 ADSP 侧 net-id，需确认它与 AP 眼里"远端节点号"是同一语义（不是 transport 内部编号）；
3. **HELLO 的 src/dst**：厂商 `qrtr_hello_work()` 用 `from = {local_nid, CTRL}`、`to = {node->nid, CTRL}`，即定向单播，不是广播；
4. **endpoint 注册时的节点分配**：厂商 `qrtr_endpoint_register(ep, net_id)` 会 `qrtr_node_assign()` 直接入 radix tree；
5. **后续 ServReg/QMI 使用的节点地址**：QMI 客户端（`qmi_add_lookup`、PDR）解析出来的地址必须与 2 一致，否则 lookup 与数据路径会分叉。

a1 若拿到响应，a2 的首要任务是把这 5 项与厂商逐条对齐，而不是只改一个数字。

---

## 8. 产物

`out/candidate-v72a1-qrtr-hello/`

| 文件 | 说明 |
|---|---|
| `Image-mrr-w29` | `45925a84…`（v70 为 `3f945bfe…`） |
| `Image-mrr-w29.gz` | `929c6e38…` |
| `sm8250-…-v57.dtb` | `fe91ec2f…`，与 v57 逐字节相同 |
| `0016-…-DIAG.patch` | `8da7008b…` |
| `kernel.config` / `.diff` | 与 v61 config 的差异仅 `CONFIG_SND_SOC_MRR_KONA` 丢失（与 v70 一致） |

`out/dualboot-mrr-w29-v72a1/`

| 文件 | 说明 |
|---|---|
| `recovery-mrr-w29.img` | `ca20e184…`（v70 为 `595617f7…`） |
| `recovery_vbmeta-mrr-w29-unlocked.img` | `fa71290a…`，与 v70 完全相同 |
| `recovery-work/linux.fit` | FIT 内 kernel 哈希 `929c6e38…`，与候选一致；FIT 大小 36 001 216 B |

符号校验：`nm vmlinux` 有 `T qrtr_endpoint_send_hello`，两条日志字符串均已编入。

---

## 9. 刷机前置与回滚

- 先起串口捕获（`scripts/capture-serial.ps1`），再刷 `recovery` + `recovery_vbmeta`；
- 回滚：`out/dualboot-mrr-w29-v61/`（稳定）、`out/dualboot-mrr-w29-v70/`（对照基线）；
- v71（只改 DTB 的 PD 实验）继续保留未刷，等 a1 有结论再决定顺序。

---

## 10. 已知局限

- 本版没有 FTRACE（按你的要求不与 HELLO 混在同一诊断版），所以"收到的是什么报文"只能靠 `qrtrprobe` 的行为与 dmesg 推断；若 a1 出现"IRQ 增长但节点未建立"，下一版单独做一个只开 tracepoint 的构建。
- ①里 `dst=-1` 是 AUTO 端点的必然结果（`qrtr_node_enqueue` 对 CTRL 端口用 `node->nid` 作目的节点）。如果 ADSP 的 QRTR 严格校验目的节点号，它可能直接丢弃——这正是 a2 存在的理由，a1 的结果不能单独用来否定 H1。
