# v72a1b — QRTR 主动 HELLO：刷机前三项边界检查

日期：2026-11-16 21:1x
基线：v70 内核（7.2.0-g71f4068cb254-dirty + 持久补丁 + 0015）+ v57 DTB（逐字节不变）
补丁：`patches/diag/0016-qrtr-hello-on-register-DIAG.patch`（**+126 / -0，3 文件**）
状态：**已构建、已打包、未刷机**（设备仍在 v70 上运行）

---

## 0. 本版相对 v72a1 改了两处，需要你确认

| 改动 | 理由 |
|---|---|
| 新增 **RX 侧打印**：`qrtr_endpoint_post()` 对前 32 个被接受的包打印 `type/src/dst/刚分配的 nid` | 你列的观测点第 3 条是"QRTR 是否收到远端 HELLO 或其他控制报文"。v72a1 只有 TX 日志，这一点在本机**完全不可观测**（`CONFIG_FTRACE`/`DYNAMIC_DEBUG` 都没开，无 tracepoint、无 debugfs 计数器）。不补这一条，实验的第三段判读就是空的。 |
| HELLO 从"只发一次"改为 **3 次（3 s / 13 s / 23 s）**，仍是有界、无门控、无队列、无每节点状态 | 上游 10-19 补丁明确写了：刚启动的 remoteproc 可能还没发布 rx intent，首包必然失败。若只发一次，失败与本机"远端根本不答"无法区分。你给的表里也是"多次在不同启动时机均失败"才提高 H2 可信度。若你要求严格单发，把 `QRTR_DIAG_HELLO_SHOTS` 改成 1 重编即可，其余不变。 |

其余保持 v72a1 定下的边界：不加 `hello_sent`、不加 `tx_backlog`、不对非 HELLO 报文做 `-EAGAIN` 门控、不改 `qrtr_node_enqueue()` / `qrtr_sendmsg()` / `ns.c`、不动 DTS / PDR / 音频树。

---

## 1. 检查一：HELLO 的目的地址语义

**结论：`dst=-1` 在 AUTO 端点上是对的，它等价于广播；它与厂商的 `net-id=2` 单播是两回事。**

代码链（逐行核对）：

1. `qrtr_endpoint_register(&qdev->ep, QRTR_EP_NID_AUTO)`；
   `node->nid = QRTR_EP_NID_AUTO`，即 `-1`（`net/qrtr/qrtr.h:10`）。
2. `qrtr_node_assign(node, QRTR_EP_NID_AUTO)` 在 `nid == QRTR_EP_NID_AUTO` 时**直接 return**，节点不进 `qrtr_nodes` 基数树 —— 所以此刻"不存在节点号"。
3. 我们的 helper 里 `to.sq_node = node->nid`（= -1），`to.sq_port = QRTR_PORT_CTRL`；
   `qrtr_node_enqueue()` 对控制包走 `hdr->dst_node_id = cpu_to_le32(node->nid)`，
   于是线上值 = `0xffffffff` = `QRTR_NODE_BCAST`（`include/uapi/linux/qrtr.h:8`）。
4. 也就是说，这条 HELLO 与 `qrtr_ns_init()` 在 0.047 s 发出的那条广播 HELLO **线格式完全一致**，唯一区别是时机（这条发生在 ADSP 起来之后）。

厂商对照：

| 项 | 主线（本版） | 厂商 4.19 |
|---|---|---|
| src_node | `qrtr_local_nid` = 1（`af_qrtr.c:102`） | `qrtr_local_nid` = 1（`qrtr.c:125`） |
| 端点节点号 | AUTO = -1，永不入树 | DT `qcom,net-id` = 2（`smd.c:77`），入树 |
| HELLO 目的 | `to.sq_node = node->nid` → 广播 0xffffffff | `to.sq_node = node->nid` → **单播 2**（`qrtr.c:1172-1177`） |

`qrtr_hello_work()` 的代码形状与我们**同源**（都是 `to.sq_node = node->nid`），差别只在 `node->nid` 的来源。所以 a1 测的是"**对端能否接受以 AUTO/广播地址发出的 HELLO**"，不是"`net-id=2` 机制是否可用"。这正是 a2 存在的理由，也是"a1 沉默不能否定 H1"的技术根据。

对端是否接受广播目的地址：厂商 RX 路径对控制包**不做** `dst_node != local_nid` 拒绝（`qrtr.c:1038-1050` 只对 `RESUME_TX`/`DATA` 做该检查），控制包一律送 ctrl 端口。所以广播 HELLO 在 Qualcomm QRTR 语义上是合法的；但若华为镜像另有校验，就会静默丢弃 —— 无法从代码断言，只能实测。

本版已把该语义写进日志：`node=-1(0xffffffff) src=1/0 dst=4294967295/0 len=20`，避免再被误读成"节点号算错了"。

---

## 2. 检查二：work 生命周期

`remove()` 现在是：

```c
qdev->removing = true;                    /* 1. 先阻止重新排队 */
cancel_delayed_work_sync(&qdev->hello_work);  /* 2. 再等正在跑的那一次结束 */
qrtr_endpoint_unregister(&qdev->ep);      /* 3. 最后注销 endpoint */
```

为什么必须是这个顺序：

- `qrtr_endpoint_unregister()` **不清 `ep->node`**，只做 `node->ep = NULL` + `kref_put()`。若 HELLO 在注销之后才跑，就会解引用一个可能已释放的 `qrtr_node` —— 这是典型的 UAF 窗口。
- 本版 HELLO 会自我重排（最多 3 次），所以只 `cancel` 不够：取消后运行中的那次可能又把 work 排回去。`removing` 标志先落，`cancel_delayed_work_sync()` 才有确定语义。

其它路径：

- `probe()` 里 `INIT_DELAYED_WORK` 与 `schedule_delayed_work` 都在 `qrtr_endpoint_register()` 成功**之后**，所以 work 执行时 `ep->node` 必然有效；
- `remove()` 只由 rpmsg 通道拆除触发（本驱动 built-in），不会与 probe 并发；
- 剩余已知代价（不影响正确性，仅影响拆除耗时）：若 `remove()` 恰好撞上 work 阻塞在 `qcom_glink_request_intent()` 的 10 s 等待里，`cancel_delayed_work_sync()` 会陪着等最多 10 s。诊断版可接受，不做额外处理。

---

## 3. 检查三：skb 的释放路径

`qrtr_node_enqueue()` 在所有分支都**消费**掉 skb，helper 之后不再持有它：

| 分支 | skb 归属 |
|---|---|
| `qrtr_tx_wait() < 0` | 函数内 `kfree_skb()` 后返回 |
| `node->ep == NULL`（`-ENODEV`） | 函数内 `kfree_skb()` |
| `skb_put_padto()` 失败 | `skb_pad()` → `__skb_pad(skb, pad, true)`，**free_on_error=true**，已释放；`if (!rc)` 挡住后续 xmit |
| 正常 | 交给 `node->ep->xmit()` = `qcom_smd_qrtr_send()`：失败 `kfree_skb()`、成功 `consume_skb()` |

补充两点：

- HELLO 的 `type != QRTR_TYPE_DATA`，`qrtr_tx_wait()` 对非数据包**立即返回 0**，所以控制包不进 flow-control 等待，不存在"HELLO 被 confirm_rx 卡住"。
- `qrtr_alloc_ctrl_packet()` 预留了 `QRTR_HDR_MAX_SIZE` 头部空间，`qrtr_node_enqueue()` 里的 `skb_push(sizeof(hdr))` 不会因 headroom 不足失败。

结论：**无双释放、无泄漏、无遗留引用**；helper 自身只在 `qrtr_alloc_ctrl_packet()` 返回 NULL 时报 `-ENOMEM`，那时没有 skb 需要释放。

---

## 4. 新增 RX 观测点为什么放在 `qrtr_endpoint_post()` 里

放在 `qrtr_node_assign(node, cb->src_node)` **之后**，因此：

- 出现 `qrtr: RX ...` = 报文真的从远端来了，**并且**被 QRTR 接受、节点号已登记；
- 非法报文不会打印这一行，但仍会走 `smd.c` 已有的 `invalid ipcrouter packet` 那条 `dev_err`，两条路径合起来覆盖全部入向流量；
- 打印上限 32 条（`atomic_inc_return(&qrtr_diag_rx) <= 32`），不会在正常流量下刷屏；
- 里面对 `node->nid` 的读取是无锁的只读，仅用于诊断。

---

## 5. 判读表（按你的修正版，禁止跨层推断）

| 串口观测 | 能说明 | 不能说明 |
|---|---|---|
| `rc=0` + `qrtr-smd: xmit len=20 rc=0` | 本地 glink 接受了这一帧 | DSP 收到了 |
| `rc=-ETIMEDOUT`（+ `intent request timed out`） | rx intent 请求未被满足 | **不能**判定 DSP 应用层崩溃 |
| `glink-smem` IRQ 增长 | 有新的入向活动 | 收到的是 HELLO 响应 |
| 出现 `qrtr: RX ... node_nid>=0` | 有远端报文被接受并登记节点 | ServReg 已正常 |
| 出现 ServReg 服务 | 服务发现链路打通 | AFE Vote 会成功 |
| 3 次均失败 + 无 RX + IRQ 不动（~30 s 窗口） | **提高** H2 可信度 | 仍非证明，需 a2 排除地址语义 |

特别保留一条：**首次 HELLO 超时不得直接转向修改 ADSP 固件或 aux 镜像。**

---

## 6. 产物

| 项 | 值 |
|---|---|
| `out/candidate-v72a1b-qrtr-hello/Image-mrr-w29` | `3ad54733d0cd5b2a…` |
| `Image-mrr-w29.gz` | `d8f8fff9e8a48da1…`（= FIT 内 kernel 哈希） |
| DTB | v57 原样 `fe91ec2fc49cb3f6…` |
| `out/dualboot-mrr-w29-v72a1b/recovery-mrr-w29.img` | `e531f6c86c5e0845…`（21:15，FIT size 36001816） |
| `recovery_vbmeta-mrr-w29-unlocked.img` | `fa71290ab285fb16…`（与 v70/v71 完全相同） |
| config 漂移 | 仅 `CONFIG_SND_SOC_MRR_KONA` 丢失（与 v70 相同） |
| 符号 | `T qrtr_endpoint_send_hello`、`b qrtr_diag_rx` 均在 `vmlinux` |
| 脚本 | `scripts/build-candidate-v72a1b.sh`、`build-dualboot-recovery-v72a1b.sh`、`flash-dualboot-recovery-v72a1b.ps1`（默认干跑） |
| 文档 | 本文件；v72a1 原始记录见 `docs/v72a1-qrtr-hello.md` |

构建期硬断言（任一不满足即拒绝出包）：

- `net/qrtr` diff 删除行数 = 0、改动文件数 = 3；
- 无 `hello_sent` / `tx_backlog` / `QRTR_TX_BACKLOG_MAX` / `say_hello` / `qrtr_hello_work`；
- `HELLO_SHOTS == 3`、`remove()` 里存在 `removing = true`；
- RX 打印必须存在且上限为 32；
- `q6afe.c` 内 `afe->vote_result` 仍在（证明音频树还是 v70 状态）。

---

## 7. 刷机条件（按你的要求）

1. **先起串口捕获，再刷**。卡屏时 USB 不枚举，事后无法补日志。
2. DTB 用 v57，不加载 v71 的 4 个 `qcom,protection-domain`。
3. 保留 `out/dualboot-mrr-w29-v61/`（稳定）与 `out/dualboot-mrr-w29-v70/`（当前基线）。
4. 本轮不同时改 ADSP 固件 / remoteproc / AFE / Codec。
5. 首次启动后不重启，完整记录 3 次 HELLO 与全部 RX。

**本轮验收标准**：正常进 shell；3 次 HELLO 确实执行；能区分"本地 TX 接受 / intent 超时 / 远端 RX"；若收到远端报文，确认节点是否建立；**不以音频出声为验收**。

回滚：`out/dualboot-mrr-w29-v61/`。
