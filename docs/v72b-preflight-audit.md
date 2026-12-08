# v72b 刷机前审计：补丁控制流 / 观测边界 / 判读表

日期：2026-11-16 22:05
对象：`patches/diag/0017-qrtr-pdr-v72b.patch`（+156/−0，4 文件）
产物：`out/candidate-v72b-pd/`（Image `770b31ca…`）、`out/dualboot-mrr-w29-v72b/`（recovery `9656e857…`）
结论：**可以刷。补丁除两处已声明差异外不改变 PDR/QRTR 控制流；刷入后的判读不再依赖“有没有 PDR 行”，而是五环逐环核对。**

本审计只回答刷机前必须确认的四件事，不复述 v72a1b 的结果。

---

## 0. 速览

| 项 | 结论 |
|---|---|
| 0017 是否改动 PDR/QRTR 实际控制流 | **否**。全部新增打印都在解锁之后或纯读路径；唯一两处行为变化见 §1.4 |
| 行为变化 1 | 3 s 处**一次** HELLO（v72a1b 是 3 次：3/13/23 s） |
| 行为变化 2 | `remove()` 的调用顺序变了：先停 work 再 unregister（见 §1.4 的阻塞风险） |
| DTB 是否生效的可判别信号 | **1.1 s 处不再出现 `Adding APR/GPR dev`**（代码依据见 §3.1） |
| PD UP 的判读值 | `state: 0x1fffffff` 才是 UP，`0xfffffff` 是 DOWN（见 §3.5） |
| 订阅目标是否存在 | **存在**：ADSP 已公告 `svc=0x42 inst=0x4a01 node=5 port=3`，即 audio_pd 的 servreg notifier（见 §3.4） |

最后一条是本轮新增的、构建前就能确定的证据：它把 v72b 从“也许能订阅”变成“订阅目标是现成的，看它应不应答”。

---

## 1. 0017 补丁逐 hunk 审计

### 1.1 `drivers/soc/qcom/pdr_interface.c`（+10/−0）

| 位置 | 新增 | 是否改变流程 |
|---|---|---|
| `pdr_locator_new_server`（L88） | `pr_info` node/port | 否。在 `mutex_unlock(&pdr->lock)` **之后**、`schedule_work()` 之前 |
| `pdr_locator_del_server`（L110） | `pr_info` | 否。同样在解锁之后 |
| `pdr_add_lookup`（L548） | `pr_info` service/path | 否。在 `mutex_unlock(&pdr->list_lock)` 之后 |
| `pdr_handle_alloc`（L700） | `pr_info` | 否。在两个 `qmi_handle_init` 均成功、`return_ptr(pdr)` 之前 |

四点全部落在 **无锁区**，既没有 `printk` 持锁，也没有插到 `goto` 目标之前影响错误路径。`pdr_handle_alloc` 那条只在成功路径执行，失败时仍走原来的 `release_qmi_handle` 链。

### 1.2 `net/qrtr/af_qrtr.c`（+89/−0）

| 位置 | 新增 | 是否改变流程 |
|---|---|---|
| L104 | `static atomic_t qrtr_diag_rx` | 否。只增不改，不参与任何判断 |
| `qrtr_endpoint_post`（L518 后） | RX 行打印（前 32 个包） | 否。纯读 `cb`/`node->nid` |
| 同上 | NEW_SERVER 解码 + `pr_info` | 否。见下方安全性说明 |
| 同上 | 前 8 包 `print_hex_dump`（≤64 B） | 否。纯读 |
| `qrtr_endpoint_send_hello()`（新增函数） | 构造并 `qrtr_node_enqueue` 一帧 HELLO | **新增能力**，但 QRTR 核心不调用它，只有 smd.c 的诊断 work 调用 |

安全性三点：

1. `size` 在进入本段前已被 `if (!size || size > len || len != ALIGN(size,4)+hdrlen) goto err;` 校验，`data + hdrlen` 之后有效字节数就是 `size`，所以 `memcpy(&ann, data+hdrlen, sizeof(ann))` 与 `print_hex_dump(..., min(size,64))` 都在界内。
2. NEW_SERVER 在更早的检查里已要求 `size >= sizeof(struct qrtr_ctrl_pkt)`，因此本段的 `size >=` 判断恒真——它不会让任何原本被接受的包走到不同分支。
3. `qrtr_node_enqueue`、`qrtr_sendmsg`、`ns.c` 一行未动。

### 1.3 `net/qrtr/smd.c`（+54/−0）

`qcom_smd_qrtr_send()` 里的 `xmit len/rc` 打印在 `rpmsg_send()` **返回之后**，只读局部变量；`static atomic_t diag_tx_logged` 同样不参与判断。

### 1.4 仅有的两处行为差异（必须写进实验条件）

**(a) HELLO 从 3 次降为 1 次。** `QRTR_DIAG_HELLO_SHOTS 3 → 1`，只保留 +3 s 那一发，13 s / 23 s 两发删除。理由：已证单播 HELLO 被忽略，多发热只是给实验加噪声。

到期时间不要按 3.000 s 预期：`3*HZ` = 750 jiffies 会被定时器轮盘上取整到 768 jiffies = **3.072 s**，再加 system_wq 排队延迟。v72a1b 实测 4.32 s（排队延迟约 1.25 s），所以 v72b 落在 **3.1–4.4 s 都正常**。

**(b) `remove()` 顺序改变。** 现在是 `removing = true` → `cancel_delayed_work_sync()` → `qrtr_endpoint_unregister()`。

这是诊断代码必须的顺序（否则 work 可能在 unregister 之后才跑），但它有一个可见副作用：`cancel_delayed_work_sync()` 会等待正在执行的 work 返回。如果此刻那一发 HELLO 正卡在 glink 等 rx intent（最长 10 s），`remove()` 就会跟着等。

判读影响：**在 v72b 上做 ADSP `stop`/`start` 时，stop 可能比平时慢最多 10 s，这不是挂死。** 不要因为这个现象去改 remoteproc 或 glink。

---

## 2. v72a1b → v72b 实验条件差异清单

以下五项同时变化，任何日志差异都必须在枚举完这五项之后才谈归因：

| # | 变量 | v72a1b | v72b | 性质 |
|---|---|---|---|---|
| 1 | DTB | v57（无 PD 属性） | v71-pd（4 × `qcom,protection-domain`） | **唯一功能变量** |
| 2 | HELLO 次数 | 3（3/13/23 s） | 1（3 s） | 实验条件 |
| 3 | NEW_SERVER 解码 | 无 | 有（svc/inst/node/port 从线上读） | 观测 |
| 4 | 前 8 包 hexdump | 无 | 有（≤64 B/包） | 观测 |
| 5 | PDR 注册侧打印 | 无 | 4 处 | 观测 |

**因此：v72b 里“13 s、23 s 没有再发 HELLO”不是 DSP 行为变化，是补丁变化。** 而“PDR 行出现”是第 1 项 + 第 5 项共同的结果——第 5 项只提供可见性，不提供行为。

---

## 3. PDR 订阅链的可见性（五环 + 状态，共六个观察点）

### 3.1 为什么“1.1 s 没有 `Adding APR/GPR dev`”就是 DTB 生效

`drivers/soc/qcom/apr.c:of_register_apr_devices()` 在 `svc_path == NULL`（probe 那一趟）时：

```c
} else {
        /* skip APR services whose PD lookups are registered */
        if (ret == 0)
                continue;
}
```

`ret` 是读取该子节点 `qcom,protection-domain` 的返回值。**带属性的子节点在 probe 阶段被跳过**，只有 PD UP 之后由 `apr_pd_status()` → `of_register_apr_devices(dev, svc_path)` 补注册，那时才打印 `Adding APR/GPR dev`。

v72a1b 在 1.136–1.276 s 打了 `4:3 / 4:4 / 4:7 / 4:8` 四条。v72b 给这四个节点都加了属性，所以：

- **1.1 s 处一条 `Adding APR/GPR dev` 都没有** → 属性确实被读到（DTB 生效）
- 若四条照旧出现在 1.1 s → 属性没生效（比如加到了错误的父节点下），此时后面所有 PDR 判断都不作数
- 若四条出现在 **PD UP 之后** → 不仅属性生效，而且 `register_listener` 的应答里 `curr_state` 已经是 UP

第三条是本轮最值得注意的判读：它比“看到 indication”更早、更硬，因为 `pdr_notifier_work()` 在收到 register 应答后**立即**用 `resp.curr_state` 调一次 `pdr->status()`，不依赖 DSP 另外发通知。

### 3.2 五环代码路径

| 环 | 代码 | 线上动作 | v72b 可见性 |
|---|---|---|---|
| 1 创建 handle | `apr_probe` → `pdr_handle_alloc` | 无 | `PDR: v72b handle allocated` |
| 2 登记订阅意图 | `of_apr_add_pd_lookups` → `pdr_add_lookup("avs/audio","msm/adsp/audio_pd")` | 无 | `PDR: v72b lookup added service='avs/audio' path='msm/adsp/audio_pd'` |
| 3 找 locator | `qmi_add_lookup(0x40, v1, i1)` → `pdr_locator_new_server` | NEW_LOOKUP / NEW_SERVER(0x40) | `PDR: v72b locator announced node=1 port=16385` |
| 4 取域列表 | `pdr_locate_service` → `GET_DOMAIN_LIST(0x21)` 到 node1/0x4001 | QMI 请求/应答 | **成功静默**；失败打 `PDR: service lookup for avs/audio failed: …` |
| 5 订阅 PD | `qmi_add_lookup(0x42, v1, i74)` → `pdr_notifier_new_server` → `pdr_register_listener` | NEW_LOOKUP / NEW_SERVER(0x42) / REGISTER_LISTENER 请求+应答（等 5 s） | NEW_SERVER 可由 `qrtr: RX new-server` 看到；请求失败打 `PDR: msm/adsp/audio_pd register listener …` |
| 6 状态 | `pdr_notification_cb` / register 应答的 `curr_state` | STATE_UPDATED | indication 有 `pr_info`；应答态只能从“APR 设备补注册”间接看出 |

### 3.3 环 4 的判读要点

`pdr_get_domain_list()` 成功时**什么也不打**。所以：

- 有 `PDR: service lookup for avs/audio failed: -110` → locator 没应答（ETIMEDOUT）
- 有 `… failed: -6`（-ENXIO）→ 应答了但域列表里没有 `msm/adsp/audio_pd`
- 两者都没有 → 域列表已成功拿到，`pds->instance` 已被填成 74

这条“静默即成功”是 v72b 唯一的反向推断，必须写在判读表里，否则容易把“没报错”读成“没执行”。

### 3.4 环 5 的目标是现成的

`qmi_add_lookup()` 的打包方式是：

```c
pkt.server.instance = cpu_to_le32(svc->version | svc->instance << 8);
```

即 **低字节 = version、高字节 = instance**；对端解包是 `version = instance & 0xff; instance = instance >> 8`。

v72a1b 通过 ns 缓存读到的 ADSP 服务表里有一条：

```
svc=0x42  inst=0x4a01  node=5  port=3
```

`0x42` = `QMI_SERVICE_ID_SERVREG_NOTIF`，`0x4a01` 解出来是 **instance = 0x4a = 74、version = 1** —— 正好等于 audio_pd 的实例号，也正好等于 AP 即将发出的查询 `(0x42, v1, i74)`。

结论有两条，都需要修正上一版审计的说法：

1. 之前写“8 个服务不含音频”过窄：不含的是 **APR 音频服务**（它走独立 glink 通道），但 **audio_pd 的 servreg notifier 就在表里**，位置 node 5 / port 3。
2. 因此 v72b 的环 5 **不依赖任何新条件**：只要 DTB 生效、环 4 拿到 instance 74，AP 就会发出 `(0x42, 0x4a01)` 的查询，ADSP 若工作正常就应当回 NEW_SERVER。

这一条把判读的重心明确移到了“ADSP 对这个已知存在的服务应不应答”，而不是“服务在不在”。

### 3.5 状态值必须按枚举读

`include/linux/soc/qcom/pdr.h`：

```c
SERVREG_SERVICE_STATE_DOWN      = 0x0FFFFFFF,
SERVREG_SERVICE_STATE_UP        = 0x1FFFFFFF,
SERVREG_SERVICE_STATE_EARLY_DOWN= 0x2FFFFFFF,
SERVREG_SERVICE_STATE_UNINIT    = 0x7FFFFFFF,
```

`PDR: Indication received from msm/adsp/audio_pd, state: 0x1fffffff` 才是 UP。看到 `0xfffffff`（少一位）就是 DOWN，不要当成“UP 但格式奇怪”。

---

## 4. 观测边界与三个陷阱

### 4.1 RX 行是全局预算，不是每次启动重置

`qrtr_diag_rx` 是**全局** atomic，上限 32 条 RX 行、前 8 条带 hexdump。v72a1b 首次启动用掉 12 条；再做一次 ADSP stop/start 就会累计。

陷阱：**预算用尽后 RX 打印完全静默**，看起来和“没有流量”一模一样。

判别方法：不要看 RX 行数，看 `/proc/interrupts` 里 `glink-smem` 的计数是否还在涨。

### 4.2 `loglevel=4` 下 `pr_info` 不进串口，但一定进 ring buffer

当前运行时 cmdline（stable-v1 initramfs 生成，自 v61 未变）是 `console=tty0 … loglevel=4`，`pr_info` 是 level 6，**不会**输出到任何控制台，只在内核环形缓冲区里。两个后果：

- 好消息：本轮的打印**不会**因为串口阻塞而扰动 1.1 s 附近的时序，v72b 与 v72a1b 在这一项上等价
- 坏消息：必须在 Linux 起来后用 `dmesg` 取，卡死就一条都拿不到

### 4.3 时序可比性

v72a1b 的 `4.32 / 14.56 / 24.80` 是 `dmesg` 的 printk 时间戳（时钟源时间，不是 jiffies），可信。但：

- v72b 只有一发 HELLO，**没有间隔可测**，所以“10.24 s 之谜”这一轮无法复现，只能靠下面 §6 的独立测量
- `1.1 s` 那个窗口里 v72b 多了 8 条 NEW_SERVER 解码 + 8×4 行 hexdump，虽然不落串口，但 `print_hex_dump` 仍要格式化进缓冲区，属于**内容可信、时序不可比**

结论：**v72b 的 1.1–1.3 s 只看内容，不看先后。**

---

## 5. 判读表（按环定位，不按“有没有声音”）

| 观测 | 定位 | 结论 | 下一步 |
|---|---|---|---|
| 无 `PDR: v72b handle allocated` | 环 1 未发生 | `apr` 没 probe 或 PDR 未编译进 | 查 DT 里 apr 节点是否 `status = "okay"`、`CONFIG_QCOM_PDR_HELPERS` |
| 有 handle，无 `lookup added` | 环 2 未发生 | 四个 `service@N` 子节点没读到属性 | 查属性是否加在 apr 节点的**直接子节点**上 |
| 有 lookup，无 `locator announced` | 环 3 未发生 | 本地 pd-mapper 的 `0x40/0x0101` 没被匹配 | 查 `qcom_pd_mapper` 是否 probe、ns 缓存里还有没有 0x40 |
| 有 locator + `service lookup … failed: -110` | 环 4 失败 | GET_DOMAIN_LIST 超时 | 对照 v72a1b 的回放结果（55 B 正常应答），先怀疑 AP 侧端口/时序 |
| 有 locator + 无报错 + 无 `RX new-server svc=0x42` | 环 5 卡在“没找到 notifier” | DSP 没回 NEW_SERVER | 转 H4 方向：DSP 名字服务对该查询不应答 |
| 有 `RX new-server svc=0x42 inst=0x4a01` + 有 `register listener … failed` | 环 5 请求被拒/超时 | 订阅到了但 DSP 不确认 | 记录 `resp.error` 或 `-110`，这是**新的**失败模式，比之前任何观测都细 |
| 有 `register listener` 无报错 + `Adding APR/GPR dev` 推迟出现 | 环 5 成功 | register 应答 `curr_state` = UP | H3b 成立；再看 vote |
| 有 `Indication … state: 0x1fffffff` | 环 6 | PD 主动上报 UP | 同上 |
| 有 `Indication … state: 0xfffffff` | 环 6 | PD 是 DOWN | DSP 侧 audio PD 未起，或刚崩溃过 |

三条纪律：

1. `state UP` 不等于 vote 会成功；`没有 indication` 也不等于 DSP 内部 audio_pd 没起（register 应答里的 `curr_state` 同样能说明，只是不直接可见）。
2. 任何一环缺失都要先排除“观测手段没覆盖”，再谈机制。
3. 本轮不同时改 AFE vote / SoundWire pinctrl / WCD938x。音频树保持 v70 状态。

---

## 6. 刷入后按此顺序取证据

```bash
# 0) 先确认起来了，且版本对
uname -a; cat /proc/cmdline

# 1) 一次性把完整启动日志落到文件（先取，别重启）
dmesg > /tmp/v72b-dmesg.txt; wc -l /tmp/v72b-dmesg.txt

# 2) 五环逐环核对
dmesg | grep -E "PDR:|Adding APR/GPR dev|aprsvc:|gprsvc:"
dmesg | grep -E "qrtr: RX|qrtr-smd|qrtr: HELLO"

# 3) 名字服务全表（应与 v72a1b 的 8+1 条一致）
./qp9 look 1 0 0

# 4) PD 是否 UP（两条独立路径：indication 或 APR 补注册的时间戳）
dmesg | grep -n "Indication received"
dmesg | grep -n "Adding APR/GPR dev"

# 5) vote 是否得到应答（本轮只看，不改）
dmesg | grep -n "AFE failed to vote\|vote response"

# 6) 流量是否真的还在（RX 预算用尽时唯一可信的计数器）
grep glink-smem /proc/interrupts; sleep 10; grep glink-smem /proc/interrupts
```

第 6 步同时给出 §4.1 的判别，以及一个可选的 jiffies 速率测量：

```bash
# 让一个 CPU 保持忙，避免 NO_HZ_IDLE 停 tick；10 s 内 arch_timer 中断增量应 ≈ 2500
( while :; do :; done ) & pid=$!
a=$(awk '/arch_timer/{s+=$2} END{print s}' /proc/interrupts); sleep 10
b=$(awk '/arch_timer/{s+=$2} END{print s}' /proc/interrupts); kill $pid
echo "arch_timer IRQ in 10s: $((b-a))  (HZ=250 期望 2500±2)"
```

若结果在 2500 附近，说明 tick 速率本身正常，v72a1b 的 10.24 s 只能由定时器轮盘量化解释（见 `docs/v72a1b-audit.md` §1.4 的修订）。

---

## 7. 回滚

`out/dualboot-mrr-w29-v61/`（稳定）。v70 / v71 / v72a1b / v72b 四份镜像均保留，vbmeta 自 v70 起未变。
