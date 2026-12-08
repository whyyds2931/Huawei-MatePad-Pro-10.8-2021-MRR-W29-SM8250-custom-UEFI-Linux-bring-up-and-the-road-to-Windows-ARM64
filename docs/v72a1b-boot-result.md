# v72a1b 实测结果 — QRTR 主动 HELLO 实验（负结果，但推翻了两条旧结论）

设备：MRR-W29，内核 `7.2.0-g9814fb2a88ea-dirty`（v70 基线 + 0016 诊断补丁）
启动：正常进 shell，**无 RCU stall**
DTB：v57 原样（无 `qcom,protection-domain`）

---

## 1. 实测时间线（dmesg，唯一一次启动，未重启）

| 时间 | 事件 | 解码后的含义 |
|---|---|---|
| 0.047 | `NET: Registered PF_QIPCRTR` | 主线 ns 初始化，此时无任何节点 |
| 1.123182 | `RX type=2 src=5/-1 dst=-1/-1` | **ADSP（node 5）主动发来 HELLO（广播）** |
| 1.124–1.174 | `RX type=4 ×8 src=5/-1 dst=1/-1` | **8 个 NEW_SERVER**：ADSP 公布了 8 个服务 |
| 1.124270 / 1.124992 / 1.130551 | `RX type=1 src=5/6 dst=1/16385` size=25/29/19 | **QMI DATA**：ADSP 的 servreg 客户端向我们的 pd-mapper（svc 0x40 inst 1 → port 0x4001）发问 |
| 1.123948 / 1.123964 / 1.124867 / 1.125171 / 1.130934 | `qrtr-smd: xmit len=52/52/56/56/88` | AP 侧回复（52/56 = 20 字节控制包；**88 = 56 字节 QMI 应答**，即域列表） |
| 1.136–1.276 | `Adding APR/GPR dev: aprsvc:service:4:3/4:4/4:7/4:8` | APR 服务注册（无 PD 等待） |
| 4.319646 | `HELLO enqueue node=5(0x00000005) ... rc=0` | 第 1 次主动 HELLO，**单播到 node 5** |
| 4.319650 | `AFE failed to vote (3)` | 与第 1 次 HELLO 同毫秒，AFE 投票超时 |
| 14.560 / 24.800 | 第 2、3 次 HELLO，`rc=0` | 均无任何回包 |
| 151.543 | `qmi_decode: Inval element info` | 探针的 GET_DOMAIN_LIST 编码不合规（探针 bug，非内核问题） |

运行时快照：

- `glink-smem` 中断：**125，12 秒采样两次完全不变**（期间 AFE 投票尝试了 3–4 次）；
- `qrtr: RX` 总数：**12 条，全部落在 1.123–1.174 s**；
- `AFE failed to vote (3)` 每 3.328 s 一次，持续到 30.9 s 之后；
- rpmsg 通道：`IPCRTR`、`LOOPBACK_CTL_LPASS`、`apr_audio_svc`、`fastrpcglink-apps-dsp`、`mhi_sat`、`pcie_drv`（无 `sys_mon`、无 `glink_ssr`）；
- `remoteproc0/state` = `running`。

---

## 2. 两个必须先纠正的旧结论

### 2.1 H1（DSP 等 AP 先发 HELLO）被推翻

ADSP 在 **1.123 s 主动发了 HELLO**，早于我们 4.319 s 的第一发。角色不是"AP 先开口"，而是**对端先开口、我们的 ns 回了**。
我们后面 3 次主动 HELLO 全部 `rc=0`、零回应 —— 说明"补发 HELLO"这条路本身没有价值。

### 2.2 "ADSP 的 QRTR 从未建立 / 0 个服务"这个判断，机制上是错的

v70 那次审计的结论是：QRTR 一个服务都没有、DSP 从未发包、链路只到 glink 通道层。本次带 RX 观测后看到的实际是：

- 对端**确实**发了 HELLO；
- 对端**确实**公布了 8 个 NEW_SERVER；
- 对端**确实**在用 QMI 跟我们的 pd-mapper 谈 servreg（`dst=1/16385` 就是 AP 侧 locator 端口），而 AP 也回了 88 字节的应答。

所以 QRTR 传输层、ns、QMI、servreg 会话**都真实发生过**。v70 探针之所以报"0 服务"，有两个叠加原因：

1. 主线 ns 的服务表按 `(service, instance)` **精确匹配**，探针只扫了 `instance=1`；ADSP 公布的服务若用别的 instance（我们自己的 locator 就是 `inst=257`），扫不到；
2. 探针运行时（>30 s）DSP 早已沉默，广播 HELLO 只能收到我们自己的 pd-mapper。

**结论修正**：不是"QRTR 没建立"，而是"**QRTR 建立后约 1.2 s，DSP 侧整体停摆**"。这两个说法指向完全不同的下一步。

---

## 3. 现在真正的异常点

```
1.12 – 1.17 s   DSP：HELLO + 8×NEW_SERVER + 3×QMI      ← 活着，且在主动握手
1.17 s 之后      DSP：零发送（IRQ 恒定 125，30 s+）
                 AP ：3×HELLO + 数十次 AFE vote         ← 全部石沉大海
```

即：**握手期一切正常，之后入向彻底静默**。这不是"AM 不回应投票"这么局部，而是"ADSP 应用层在启动握手中途停住了"。

可区分的原因只剩两条：

- **H3（当前最有力）**：ADSP 的 audio PD 在启动握手中被降级/关闭。因为我们 DT 没有 `qcom,protection-domain`，AP **从不注册 PDR listener**；对端 servreg 查完域列表后发现"没有订阅者"，audio PD 不进 UP（或 UP 后立即 DOWN），AFE 于是对投票静默丢弃。
- **H4**：ADSP 应用层崩溃/挂死。但 `remoteproc0/state=running`、无 crash/SSR 日志、无 `fatal` IRQ —— 目前没有支持它的证据。

H3 与观测完全兼容：pd-mapper 的静态表里确实有 `msm/adsp/audio_pd`（instance 74）↔ `avs/audio` 的映射，所以对端拿得到域名，缺的只是"有人订阅"。

---

## 4. 下一步：v72b（构建，不刷机，等你确认）

内容最小化，只引入 PD 一个变量，同时保留观测：

| 项 | 取值 |
|---|---|
| 内核 | v72a1b 同源，RX 观测保留；**HELLO 改为 1 次**（已证明无效，只留一次作为对照） |
| DTB | v71 的那份（4 个 `qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd"`），逐字节复用 `out/candidate-v71-pd/` |
| 音频树 | 继续冻结（q6afe 保持 v70 的 0015） |
| 新增观测 | NEW_SERVER 报文里打印 `service/instance/node/port`；PD 状态变化（`apr_pd_status`）打印 |

判读：

| 观测 | 含义 |
|---|---|
| 出现 AP 侧 `PDR: …` / `REGISTER_LISTENER` 交互，随后 `Adding APR/GPR dev` **推迟到 PD UP 之后** | H3 成立：订阅补上了，PD 开始有状态机 |
| 始终没有 `Adding APR/GPR dev`，且 vote 日志消失 | PD 从未 UP：APR 在等；说明对端没有把 audio PD 报成 UP —— 要转向对端为什么会 DOWN |
| PD UP 出现、APR 注册、vote **仍然**超时 | H3 不足以解释，回到"AFE 对 vote 的静默丢弃"，查 hw_block_id 与 DSP 侧 ACDB/校准前置 |
| boot 卡屏 / RCU stall | 与 v70/v72a1b 矛盾，先回滚 v61 单独查启动回归 |

---

## 5. 顺手记下的两个工具缺陷

1. **探针 GET_DOMAIN_LIST 编码错**：`servreg_get_domain_list_req_ei` 的 TLV 0x01 是 `QMI_STRING`、`elem_len = SERVREG_NAME_LENGTH+1`（固定长），必须按固定长度补 NUL 发送；我们按变长发，内核 `qmi_decode` 直接报 `Inval element info`（151.5 s 那条就是它）。修法：TLV 长度补到固定值。
2. **探针的 node 2/3 硬编码作废**：本机对端是 **node 5**（不是 kona.dtsi 里的 `net-id=2`）。后续所有直连测试都要改成从 ns 拿到的实际节点号。
3. 刷机前"先起串口"这条在本机**做不到**：`COM27` 是 Linux 侧 USB gadget（VID_0525:PID_A4A7），fastboot 下不存在。启动日志只能等 Linux 起来后从 `dmesg` 取。几份刷机脚本里的提示语需要改。

---

## 6. 版本台账

| 版本 | 状态 |
|---|---|
| v61 | 稳定回滚 |
| v70 | AFE vote 修复基线（已验证能启动） |
| v71 | 只换 DTB（4×PD），内核 = v70，**未刷** |
| v72a1 | 一次性 HELLO，未刷 |
| **v72a1b** | **已刷，已验证**：启动正常、3 次 HELLO、RX 观测生效、结论见上 |
| v72b | 建议：v72a1b 内核（HELLO×1 + NEW_SERVER 明细）+ v71 DTB，待构建 |
