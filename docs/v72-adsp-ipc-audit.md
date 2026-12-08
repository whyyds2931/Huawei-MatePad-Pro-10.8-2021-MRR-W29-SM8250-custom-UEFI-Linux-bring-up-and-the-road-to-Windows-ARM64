# ADSP IPC 逐层审计：从 glink 到 ServReg 的最早断点

日期：2026-11-16 21:0x
对象：MatePad Pro 10.8 2021（MRR-W29，SM8250-AC），当前运行 v70（`7.2.0-g71f4068cb254-dirty #30`）
性质：**只读审计 + 静态源码对照，未改代码、未刷机**

---

## 0. 一句话结论

最早断开的环节是 **QRTR 节点建立（HELLO 握手）**，不是 glink 通道、不是 rpmsg 绑定、不是 PDR 报文格式：

- 主线内核**唯一一次** QRTR HELLO 发生在 `0.047417s`，此时 ADSP 还没上电（`0.753264s`）；广播遍历的是空链表，`qrtr_bcast_enqueue()` 返回 0，所以 dmesg 里连一条错误都没有。
- 此后主线**永不重发** HELLO。`qrtr_endpoint_register()` 用 `QRTR_EP_NID_AUTO`，节点号只在收到 DSP 第一个包时才登记（`qrtr_endpoint_post()` 里的 `qrtr_node_assign(node, cb->src_node)`）。
- DSP 侧也从未主动发包：`glink-smem` 中断在 ADSP 重启后停在 **206**，此后（自 1935s 至今）零增长。
- 结果：QMI/SSCTL、ServReg、APR 全部没有对端 → audio PD 永不 UP → AFE vote 被丢弃 → `va_macro -110`。

对照厂商 4.19：`net/qrtr/smd.c:77` 从 DT 读 `qcom,net-id`（ADSP = **2**），`net/qrtr/qrtr.c:1233` 在 `qrtr_endpoint_register()` 末尾 `kthread_queue_work(&node->kworker, &node->say_hello)`。**厂商内核永远是 AP 先开口**，主线永远是等对端先开口。这个模型差异就是本轮找到的最早断点。

---

## 1. 分层证据表

| 层 | 检查项 | 实测/静态证据 | 强度 |
|---|---|---|---|
| L0 | remoteproc 启动 | `state=running`，`fw=qcom/sm8250/huawei/mrr-w29/adsp.mdt`；`0.702800 available` → `0.753264 powering up` → `0.883653 now up` | 已证实 |
| L1 | glink 通道建立 | 6 个远端发起通道：`IPCRTR`、`apr_audio_svc`、`fastrpcglink-apps-dsp`、`LOOPBACK_CTL_LPASS`、`mhi_sat`、`pcie_drv`（均 `-1.-1`） | 已证实 |
| L1 | glink 数据面 | `glink-smem` IRQ = **206**，自 1935s ADSP 重启后冻结；重启前为 85 | 已证实（DSP 零发送） |
| L2 | rpmsg 绑定 | `IPCRTR → qcom_smd_qrtr`、`apr_audio_svc → qcom,apr` 已绑定；其余 5 个通道无驱动（正常） | 已证实 |
| L3 | QRTR 传输注册 | 驱动已注册（`qcom_smd_qrtr_probe()` 成功路径无打印，只能由绑定结果反推） | 已证实 |
| L3 | QRTR **节点号** | 无节点：`qrtrprobe` 扫 1..0x60 = 0 服务；连 node 2/3 返回 `ECONNRESET` | 已证实（节点表为空） |
| L4 | QRTR nameserver | 内核 ns 在线（本地 HELLO 有回环应答）；远端 ns 不可达 | 已证实 |
| L5 | QMI / SSCTL / ServReg | 无 lookup 解析、无流量；`sysmon` 无任何日志 | 由 L3 推出的必然结果 |
| L6 | APR / AFE | vote 每 3.328s 一次共 20 次全超时；无 `vote response too short`、无 `Unknown cmd`、无 `APR:` 报错 | 已证实 |
| L6 | 音频 | `va_macro 3370000.codec: probe failed with error -110` | 已证实 |

### 关于 `/sys/bus/qrtr`
主线 QRTR **不导出任何 sysfs 节点**（实测 `ls /sys/bus/qrtr` → No such file or directory），也没有 debugfs 计数器；且本机内核 `CONFIG_FTRACE` 未开、`CONFIG_DYNAMIC_DEBUG` 未开，所以 `include/trace/events/qcom_glink.h` 那套 tracepoint 全部被编译掉。**帧级证据目前拿不到，这是 v72 必须补的观测能力**。节点是否存在只能通过行为（探针）反推。

---

## 2. 因果链（代码级）

主线：

```
qrtr_proto_init()                        // 0.047417s，built-in，早于 remoteproc
  └─ qrtr_ns_init()
       └─ say_hello(&bcast_sq)           // 唯一一次 HELLO
            └─ qrtr_bcast_enqueue()
                 └─ list_for_each_entry(node, &qrtr_all_nodes, item)   // 空链表
                 └─ return 0;            // 静默丢弃，无日志
...
qcom_smd_qrtr_probe()                    // 0.89s，DSP 公告 IPCRTR 之后
  └─ qrtr_endpoint_register(ep, QRTR_EP_NID_AUTO)
       └─ node->nid = QRTR_EP_NID_AUTO   // -1，radix tree 里不登记
       └─ return 0;                      // 不发 HELLO
```

厂商：

```
qcom_smd_qrtr_probe()
  └─ of_property_read_u32(np, "qcom,net-id", &net_id)   // ADSP = 2
  └─ qrtr_endpoint_register(ep, net_id)
       └─ qrtr_node_assign(node, 2)      // 立即登记 node 2
       └─ kthread_queue_work(&node->kworker, &node->say_hello)   // AP 主动开口
```

再加一条主线设计上的连带效应：**主线 sysmon 已经不是 glink 通道方案**，而是 `qcom_add_sysmon_subdev()` 里 `qmi_add_lookup(&sysmon->qmi, QMI_SERVICE_ID_SSCTL, 0, 0)`，走 QRTR 上的 SSCTL QMI。所以：

- 通道列表里没有 `sys_mon` 是**正常**的（主线 sysmon 驱动匹配的是 `sys_mon`，但 PAS 走的是 QMI 路径，不需要该通道）；
- ADSP 关停时 `timeout waiting for shutdown response` → `timed out on wait`，是 QRTR 无对端导致 SSCTL 请求发不出去的**连带结果**，不是独立缺陷。

---

## 3. 厂商 4.19 / 主线对照表

| 项 | 厂商 4.19（kona.dtsi / 驱动） | 主线 7.2（本机） | 影响 |
|---|---|---|---|
| ADSP QRTR 通道 | `qcom,adsp_qrtr { qcom,net-id = <2>; qcom,glink-channels = "IPCRTR"; qcom,intents = <0x800 5 0x2000 3 0x4400 2>; }` | DT 无该节点（远端发起，运行时自动出现） | 无 of_node → 无 intents，也无法读 net-id |
| 节点号 | 静态 2 | `QRTR_EP_NID_AUTO`（-1） | **最早断点** |
| HELLO 时机 | endpoint 注册即排队发送 | 仅 `qrtr_ns_init()` 一次（0.047s，早于 ADSP 上电） | **最早断点** |
| low-latency | `qcom,low-latency` 可选 → SCHED_FIFO | 无 | 次要 |
| `glink_ssr` | `qcom,adsp_glink_ssr { glink-channels = "glink_ssr"; notify-edges = <&glink_slpi>, <&glink_cdsp>; }` | DT 完全无此节点，`qcom_glink_ssr` 驱动已编入但不 probe | **不影响启动**（厂商实现只是重启通知器，见 `glink_ssr.c:120` 只注册 notifier），影响的是其它子系统重启后的清理 |
| sysmon | DT `qcom,sysmon-id = <1>` + 通道式 | QMI/SSCTL 式，走 QRTR | 关机超时的连带原因 |
| ssctl | `qcom,ssctl-instance-id = <0x14>` | 由 `sm8250-adsp-pas` 的 desc 内置，不依赖 DT | 无影响 |
| pas-id / smem-id | `<1>` / `<423>` | DT 无（主线 sm8250-adsp-pas 不需要） | 无影响（启动已成功） |
| ADSP RX intents | IPCRTR 预分配 2048×5 / 8192×3 / 17408×2 | DT 全局无 `qcom,intents` | 不阻塞：`qcom_glink_cmd_rx_intent_req_rx()` 支持按需分配 |
| 固件 | `adsp.mdt` + `b00..b18` | 同一套，`Booting fw image ... size 8476` | 一致 |

---

## 4. 对你四个检查方向的逐项回答

**1）IPCRTR 到底有没有建立 QRTR 节点？**
传输驱动绑定成功（`IPCRTR → qcom_smd_qrtr`），但**节点从未登记**。原因不是绑定失败，而是 `nid = AUTO` 且双方都没发 HELLO。你提醒得对：`ECONNRESET` 只证明本地节点表为空，不能证明 DSP 没有 QRTR 功能——这一点我在报告里已改成"节点表为空"，不再当作"DSP 无 QRTR"的证据。

**2）glink_ssr 有没有完成握手？**
主线 DT 根本没有这个节点。但核对了厂商 `drivers/soc/qcom/glink_ssr.c`：它的 probe 只注册 notifier，重启发生时才向远端发消息，**不参与启动握手**。所以它不是本次阻塞点；后续做 SSR（比如 ADSP 崩溃恢复）时必须补，否则 `notify-edges` 缺失会导致其它子系统状态不同步。

**3）ADSP 启动方式与 sysmon**
启动链本身完好（available → powering up → now up 全在 180ms 内，且 glink 版本握手成功、6 通道公告），没有 fatal / wdog 中断，`resource_table` 不存在属正常（PAS 用 glink 而非 virtio rpmsg）。sysmon 的问题已定位为"QMI/SSCTL over QRTR 不可达"，与启动无关。

**4）AFE Vote**
已冻结，本轮没有碰 `q6afe.c`、`mrr-kona.c`、WCD938x、SoundWire、AW88262。v70 的 vote 补丁保持原样，等链路通了再验。

---

## 5. 两个未决假设与判别实验

之所以还不能 100% 定死，是因为两种情形在现有观测下**表现完全相同**（都只剩 glink 活着）：

- **H1：DSP 的 QRTR 在等 AP 先发 HELLO。** 华为这版 ADSP 镜像是按厂商内核构建的，厂商内核永远 AP 先开口；DSP 侧对应实现的 `hello_sent` 门控（厂商 `qrtr.c:537`）会拦住所有非 HELLO 报文。
- **H2：DSP 应用层根本没起来**，只跑到了 glink 通道层（例如缺少 aux 镜像/启动参数，QuRT 应用任务挂了但 glink 任务还在）。

**判别实验**：让 AP 在 endpoint 注册后补发一次 HELLO。
- 收到回包（HELLO 或服务公告）→ H1 成立，链路从此打通；
- 完全没有回包、IRQ 计数不动 → H2，转查 ADSP 应用层与固件加载。

明确不做（按你的要求）：不伪造节点号去让扫描"看起来通过"，不跳过 ServReg，不改 `q6afe.c`。

---

## 6. v72 设计（两阶段，单变量，仅协议层）

### v72a1：无假设的广播 HELLO
- 内核：v70 + 在 `qrtr_endpoint_register()` 末尾补一次 `say_hello(&bcast_sq)`（同 `ns.c:777`，约 8 行；AUTO 节点下 dst_node 会是 BCAST）
- DT：**v57 原样**（不引入 protection-domain 变量）
- 目的：只测 QRTR 层，零拓扑假设

### v72a2：仅在 a1 沉默时执行
- 内核：v72a1 + ADSP IPCRTR 端点用 `nid = 2` 注册（值来自厂商 `qcom,net-id = <2>`，属恢复既有拓扑，不是编造），并向 node 2 定向发 HELLO
- DT：仍然 v57 原样
- 目的：排除"广播地址被 DSP 丢弃"这一可能

### v72b：PD attach（a 阶段有回包后才做）
- 内核：同 a；DT：v71（4 个 `qcom,protection-domain`）
- 目的：让 ServReg 真正 attach，观察 PD UP 与 vote

### 观测能力补强（v72 一并打开，零风险）
- `CONFIG_FTRACE=y`（让 `include/trace/events/qcom_glink.h` 的 tracepoint 生效）
- `CONFIG_DYNAMIC_DEBUG=y`
- 运行时可 `echo 1 > /sys/kernel/debug/tracing/events/qcom_glink/enable`，直接看 `cmd_hello_tx/rx`、`cmd_open_tx/rx`、`cmd_tx_data_rx`，把"帧级证据"补齐

---

## 7. 判读表

| 观测 | 结论 | 下一步 |
|---|---|---|
| glink IRQ 增长 + 探针看到 `0x40` locator 与 servers | H1 成立，QRTR 打通 | 进 v72b 验 PD/vote |
| IRQ 不动、探针仍 0 服务 | H2，DSP 应用层未起 | 查 aux 镜像 / 启动参数 / QuRT 日志 |
| 节点出现但无 locator | QRTR 通、ServReg 服务未注册 | 查服务名 `avs/audio` 与 `servreg-hid` 端口 |
| PD 不 UP | ServReg 未 attach | 查 `qcom,pd-mapper` 与服务实例号 |
| PD UP 但 vote 仍超时 | 才轮到 AFE 内部前置 | 查 ACDB/校准、华为私有 opcode |
| 出现 RCU stall / 卡屏 | 与 v70 结论矛盾 | 先单独查启动回归，回滚 v61 |

---

## 8. 现状与回滚

| 版本 | 状态 |
|---|---|
| v61 | 稳定回滚（`out/dualboot-mrr-w29-v61/`） |
| v70 | 诊断基线，设备当前运行中，已确认 AFE vote 无应答 |
| v71 | 已构建未刷（`out/dualboot-mrr-w29-v71/`，只改 DTB） |
| v72 | 本文档规划，未构建 |

设备侧当前状态：ADSP 被我做过一次 `stop/start` 实验，重启后 glink IRQ 85→206、通道重公告，**重启设备即恢复原状**。

---

## 9. 附件与复现

- 探针源码：`tools/qrtr-probe/qrtrprobe.c`（静态 aarch64，串口推送 `/run` 执行）
  - `./qp5 avs/audio` → 内核 ns 扫描、广播 lookup、GET_DOMAIN_LIST
- 串口工具：`scripts/capture-serial.ps1`、`scripts/serial-run.ps1`、`scripts/serial-push.py`（Git Bash 下需 `MSYS_NO_PATHCONV=1`）
- 关键日志：`logs/dmesg-v70-full.txt`
- 厂商对照源：`out/opensource/Code_Opensource/kernel/net/qrtr/{smd.c,qrtr.c}`、`drivers/soc/qcom/glink_ssr.c`、`arch/arm64/boot/dts/vendor/qcom/kona.dtsi:4179-4229`
- 主线对照源：`linux/net/qrtr/{af_qrtr.c,ns.c,smd.c}`、`linux/drivers/remoteproc/qcom_sysmon.c:624`、`linux/drivers/rpmsg/qcom_glink_native.c`
