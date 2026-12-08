# v72a1b 结果审计（构建 v72b 之前的强制核对）

日期：2026-11-16 21:30–21:50
设备状态：v72a1b 内核运行中（`7.2.0-g9814fb2a88ea-dirty`），未刷机、未重启整机
审计范围：用户提出的三个疑点 + 证据强度分级
修订：用户复核后定点修改四处（§1.4 jiffies、§2.2 服务计数、§2.3/§4 负证据、§5 H4 强度），
改动逐条记在文末 §8，原始结论不作静默替换。
结论：**三问全部有答案；另有四处推断过头，已按复核意见收回。**

---

## 0. 三问速答

| 问题 | 结论 | 证据等级 |
|---|---|---|
| 为什么"一次性 HELLO"发了 3 次 | **设计如此**（`QRTR_DIAG_HELLO_SHOTS=3`），单个 endpoint、单个 work 自排队，无重复实例 | 代码 + 计数器 + 重启复现 |
| 8 个 NEW_SERVER 是什么 | 8 个 **ADSP 侧 QMI 服务**（node 5，port 1/2/3/7/8/10/11/13），**不含**音频/APR | 内核 ns 通配查询实测 |
| 88 字节应答 DSP 是否收到 | 只能证明到"GLINK 接受"，**DSP 收到/解析不可观测**；已证明应答内容正确 | 回放实测 + 帧长映射 |

---

## 1. 疑点一：三次 HELLO 的来源

### 1.1 代码层

`patches/diag/0016-qrtr-hello-on-register-DIAG.patch` 里明确：

```c
#define QRTR_DIAG_HELLO_SHOTS     3
#define QRTR_DIAG_HELLO_DELAY     (3 * HZ)
#define QRTR_DIAG_HELLO_INTERVAL  (10 * HZ)
```

`qcom_smd_qrtr_hello_work()` 每次自增 `hello_attempt`，未到 3 次且未 `removing` 就
`schedule_delayed_work(&hello_work, QRTR_DIAG_HELLO_INTERVAL)`。即**一个 work 连续排 3 次**，
不是三个 endpoint、也不是被外部重复触发。

### 1.2 实测层

```
[ 4.319739] qrtr-smd: HELLO 1/3 done, rc=0
[14.560995] qrtr-smd: HELLO 2/3 done, rc=0
[24.800975] qrtr-smd: HELLO 3/3 done, rc=0
```

计数器 1/3、2/3、3/3，同一 endpoint。ADSP 干净重启后（1065.8 s）work 随 rpmsg 设备重建，
又从 `1/3` 开始（1069.28 / 1079.52），进一步证明状态是 per-device 而非全局残留。

### 1.3 需要修正的一点：这三条是**单播**，不是广播

日志 `HELLO enqueue node=5(0x00000005) src=1/... dst=5/...`：ADSP 在 1.123 s 已用
`src_node=5` 把自己登记进 `qrtr_nodes`，所以到了 4.3 s，`node->nid` 已是 5，
`qrtr_node_enqueue()` 写进去的是**单播到 node 5**，不是 v72a1 文档里写的 0xffffffff 广播。

结论：a1 实际测的是"对 node 5 单播 HELLO 是否被应答"，比原设计更严格；
`dst=-1` 的广播语义只存在于 `qrtr_ns_init()` 那条 0.047 s 的报文。

### 1.4 间隔 10.24 s 而不是 10.00 s（**已修订：不是时钟速率偏差**）

两次间隔分别为 **10.2412 s** 和 **10.23998 s**，完全可复现（重启后又是一对 10.24 s）。

上一版这里写的是"jiffies 速率偏慢 2.4%、实际 tick 约 244 Hz"。**这个结论是错的**，原因如下。

#### 1.4.1 实际机制：定时器轮盘按桶取整

`kernel/time/timer.c`（本树）：

```c
#define LVL_BITS   6
#define LVL_SIZE   (1UL << LVL_BITS)          /* 64 */
#define LVL_START(n) ((LVL_SIZE - 1) << (((n) - 1) * LVL_CLK_SHIFT))
```

- `LVL_START(1)` = 63 → 延迟 < 63 jiffies 走 level 0（1 jiffy 一个桶）
- `LVL_START(2)` = 63 << 6 = 4032 → 延迟 63…4031 jiffies 走 **level 1，桶宽 64 jiffies**
- `3 * HZ` = 750、`10 * HZ` = 2500 都落在 level 1

到期时刻由 `calc_index()` 上取整到桶边界：

```c
expires = (expires >> LVL_SHIFT(lvl)) + 1;
*bucket_expiry = expires << LVL_SHIFT(lvl);
```

取 `now` 对齐到桶边界时算：`(2500 >> 6) + 1 = 40`，`40 << 6 = 2560` jiffies，
`2560 / 250 = 10.24 s`。**与实测量到小数点后两位一致，且必然可复现。**

| 延迟 | 名义 | 轮盘到期 | 实测 |
|---|---|---|---|
| `3 * HZ` = 750 | 3.000 s | 768 jiffies = 3.072 s | 4.3197 s（差 1.25 s 为 system_wq 排队） |
| `10 * HZ` = 2500 | 10.000 s | 2560 jiffies = 10.240 s | 10.2412 / 10.23998 s |

#### 1.4.2 为什么不是 tick 速率

- 桶宽 64 jiffies = **256 ms 的量化误差上限**；`expires` 的绝对位置只让结果在一个桶内摆动
  （10.004–10.256 s），实测两次都贴在桶边界上，符合量化而非"稳定慢 2.4%"
- 若是 tick 真的只有 244 Hz，`sleep`、超时、watchdog 都会整体偏移，且不会恰好落在 10.24 这个
  `2560/250` 的整数比上
- 之前的"`sleep 40` 走了 40.01 s"只证明 clocksource/ktime 准，**不能**证明 jiffies 速率，
  因为 `sleep` 走的是 hrtimer，不经过 jiffies

#### 1.4.3 影响与残留问题

- 正确表述：**基于 jiffies 的超时有最多 256 ms 的轮盘量化**；`< 256 ms` 的超时量化误差为 0；
  超时越长相对误差越小。不是"全机 2.4% 偏慢"。
- `3.328 s 一次 vote` 单独存疑：832 jiffies 恰好是 level 1 的桶边界（13×64），但若请求是
  `3 * HZ`，轮盘应给 768（3.072 s），差出 0.256 s 说明该路径上还有第二个量化点或额外开销，
  **目前没有代码证据，不定性**。以后引用 vote 周期时写"约 3.3 s"，别当成精确值。
- 独立验证方法（v72b 上可做）：保持一个 CPU 忙以避开 NO_HZ_IDLE，`/proc/interrupts` 的
  `arch_timer` 计数在 10 s 内应增加 ≈2500；命令见 `docs/v72b-preflight-audit.md` §6。

---

## 2. 疑点二：8 个 NEW_SERVER 的真实身份

### 2.1 方法

主线 `ns.c:server_match()` 的语义是：

```c
if (f->service != 0 && srv->service != f->service) return 0;
if (!ifilter && f->instance) ifilter = ~0;
return (srv->instance & ifilter) == f->instance;
```

即 **service=0、instance=0 时两个维度都通配**。而 `ctrl_cmd_new_lookup()` 会遍历
`nodes -> servers` 把匹配项逐条 `lookup_notify()` 回来。所以一次本地查询就能列出**完整服务表**，
不需要刷机、不需要 debugfs、也不需要加打印。

（此前探针 `[A]` 扫描一直返回 0，是因为它把目标写成 `sq_node=0` —— `sendto` 直接失败，
返回值被忽略。node 0 不是"本地"，本地是 `qrtr_nid=1`。）

### 2.2 实测结果

```
./qp9 look 1 0 0
  <- new-server svc=0x40   inst=0x0101 node=1 port=16385   ← AP 自己的 pd-mapper
  <- new-server svc=0x0f   inst=0x2001 node=5 port=1
  <- new-server svc=0x2b   inst=0x1402 node=5 port=2
  <- new-server svc=0x42   inst=0x4a01 node=5 port=3
  <- new-server svc=0x33   inst=0x0501 node=5 port=7
  <- new-server svc=0x18   inst=0x0101 node=5 port=8
  <- new-server svc=0x1005 inst=0x0002 node=5 port=10
  <- new-server svc=0x0f   inst=0x2101 node=5 port=11
  <- new-server svc=0x301  inst=0x0001 node=5 port=13
```

表里共 **9 条 = 8 个 ADSP 服务（node=5）+ 1 个 AP 本地 pd-mapper 服务（node=1）**。
8 条 node=5 的条目与启动期 8 条 `type=4` 完全对应；port 1/2/3/7/8/10/11/13 与
ADSP 的登记顺序一致。

注意 `inst` 字段的编码：`qmi_send_new_lookup()` 里是
`instance = version | instance << 8`（**低字节 version、高字节 instance**），
所以 `0x4a01` 应读作 **instance=0x4a(74)、version=1**，`0x2001` 读作 instance=0x20、version=1。

### 2.3 两个重要修正

1. **APR 音频服务不在这张表里，但 audio_pd 的状态服务在。** `aprsvc:service:4:3 / 4:4 / 4:7 / 4:8`
   是通过**独立 glink 通道 `apr_audio_svc`**（rpmsg 设备
   `17300000.remoteproc:glink-edge.apr_audio_svc.-1.-1`）公告的，不走 QRTR。
   所以"ADSP 公告了 8 个服务"容易被读成"公告了音频服务"，实际是 8 个 **QMI** 服务。
   但其中 `svc=0x42 inst=0x4a01` 不是无关条目：`0x42 = QMI_SERVICE_ID_SERVREG_NOTIF`，
   `0x4a01` 解出 instance=74，正是 `msm/adsp/audio_pd` 的实例号——**这就是 PDR 要订阅的那个
   notifier，位置 node 5 / port 3**。上一版"不含音频"的说法过窄，已修正（详见
   `docs/v72b-preflight-audit.md` §3.4）。
2. **ADSP 不提供 servreg locator。** 表里 `svc=0x40` 只有 node=1（我们的 pd-mapper）。
   ADSP 是 **locator 的客户端**（它向我们查询域列表），不是服务端。
   这与 H3 的"AP 未注册 listener"链条并不矛盾，但说明"ADSP 侧有一个 locator 在等 AP"这种说法不成立。

服务名（0x0f / 0x18 / 0x2b / 0x33 / 0x42 / 0x1005 / 0x301）需要厂商 QMI 头才能定名；
内核侧没有查询 name 的机制（QMI 协议本身不带服务名）。**本审计不猜名字**，
只固定 (service, instance, node, port) 四元组。

---

## 3. 疑点三：88 字节 QMI 应答的证据边界

### 3.1 先修工具：之前所有"无应答"都是假的

`qmi_request()` 把 QMI 头写成 **5 字节**（type/transaction/message-id），
而内核 `qmi_decode` 要求 **7 字节**（多一个 2 字节 body length）。于是我们发出的每个请求
都被内核判为非法：

```
qmi_decode: Inval element info
failed to decode incoming message
```

这就是 v70 探针"ADSP 零服务""locator 不应答"的真正原因之一
（另一个原因是 `sq_node=0` 的 sendto 失败，见 2.1）。
补上 2 字节长度字段后，pd-mapper 立刻正常应答。

### 3.2 回放实测（直连 node 1 / port 0x4001）

```
[C] GET_DOMAIN_LIST(0x0021) for 'avs/audio'
  <- 55 bytes, type=2
  TLV 0x02 len=4  result=0 error=0x0000
  TLV 0x10 len=2  total_domains=1
  TLV 0x11 len=2
  TLV 0x12 len=28 count=1
      [0] name='msm/adsp/audio_pd' instance=74
```

对照 `qcom_pd_mapper.c` 的 sm8250 域表（`adsp_audio_pd`：domain=`msm/adsp/audio_pd`，inst=74，
services=`avs/audio`），内容完全正确。

对不存在的名字（`msm/adsp/ois_pd`）返回 **24 字节**、`total_domains=0`。

### 3.3 帧长映射：88 = 我们的"avs/audio"应答

主线 glink 帧头开销固定 32 字节，且 payload 按 4 字节对齐：

| QMI 应答 payload | 对齐后 | 线上帧长 | 启动日志中的 TX |
|---|---|---|---|
| 55（avs/audio，1 个域） | 56 | **88** | `xmit len=88` |
| 24（空列表） | 24 | **56** | `xmit len=56` ×2 |

启动期三条 TX 分别是 56 / 56 / 88，正好对应三个请求里"两个查不到、一个查到"。
再按请求长度反推（7 字节头 + 3 字节 TLV 头 + 名字）：

| RX size | 名字长度 | 命中 | 应答 |
|---|---|---|---|
| 25 | 15 | 否（sm8250 表里无该 service 名） | 24 B → 帧 56 |
| 29 | 19 | 否 | 24 B → 帧 56 |
| 19 | **9** | **是：`avs/audio`** | 55 B → 帧 88 |

结论：**我们给 DSP 的那份域列表是正确的**，且只对 `avs/audio` 一份非空。

### 3.4 四层证据的边界（按你的要求分级）

| 层 | 内容 | 状态 | 依据 |
|---|---|---|---|
| 1 | AP 发出 88 字节 | **已证** | `qrtr-smd: xmit len=88 rc=0` |
| 2 | GLINK 接受（有 rx intent，写入 FIFO） | **已证** | `rc=0`；glink 无 intent 会走 10 s 等待并返回错误 |
| 3 | DSP 实际收到 | **不可观测** | glink 无逐帧 ACK；只能看后续有无反应 |
| 4 | DSP 正确解析域列表 | **不可观测** | 同上 |

能做的间接推断只有一条：**DSP 收到后既没有重发查询、也没有发 PFR/崩溃通知、也没有任何
DEL_SERVER**——三个"预期会出现"的反应一个都没有，但"沉默"同时兼容"解析成功但后续不再说话"。
所以第 3、4 层仍然只能算**未证**，不能写进结论。

---

## 4. 顺带取得的三条新事实

1. **ADSP 干净重启可复现同一序列**（1065.78 s powering up）：
   8 条 NEW_SERVER → 3 条 QMI → 4 条 APR 注册，`glink-smem` 中断 125 → 237。
   说明固件本身每次启动行为一致，不是偶发。
2. **DSP 对"主动提问"目前零应答，但证据强度要分开算**：
   - 3 次单播 HELLO（4.3/14.6/24.8 s）：无回包。**这一条成立**——目的节点已由
     `HELLO enqueue node=5` 直接证明。
   - 直接向 node 5 发 `NEW_LOOKUP(0x04, 3)` 与 `(0x04, 4)`：`sendto=20` 成功，`replies=0`。
     **这一条不能当作独立证据**：需要先确认（a）查询报文的目的 node/port 是否是 DSP 名字服务
     的正确入口，（b）`sq_node` 是否填了本地 1（此前 `[A]` 扫描就是把它写成 0 导致 sendto 失败），
     （c）`(service, instance)` 是否对应真机上确实存在的条目——`(4,3)` 是 APR 的域内服务号，
     不是 QMI service id，语义上未必是 DSP ns 认的查询键。要等 v72b 用 `0x42/0x4a01` 这类
     已确认存在的键去问，才有判据价值。
   - `glink-smem` 全程停在 125（重启前）/ 237 之后同样不再增长。**这一条成立**，只说明入向
     IPC 中断不再增长，不区分"DSP 停摆"与"DSP 只在等别人说话"。

   合起来只能支持"**当前观测手段下 DSP 不主动回话**"，不能支持"DSP 应用层已停摆"。
3. **sysmon/SSCTL 从未建立**是**独立问题**，不并入 H4：
   整份 dmesg 里没有任何 `sysmon`/`ssctl` 字样，ADSP 的 8 个服务里也没有 SSCTL（0x12）。
   它能解释 v70 那次 `timeout waiting for shutdown response`，但要下结论还需先查清四点：
   (a) 本机固件是否本应提供 SSCTL；(b) 它是否通过 QRTR 暴露（而不是 qmi_glink/其它通道）；
   (c) shutdown 请求实际发往哪个通道（`qcom_q6v5_pas` 的 stop 路径走 glink ssr 还是 QMI）；
   (d) 是否存在厂商自有的替代通知机制。
   结论只到"**graceful shutdown 这条链在本机是断的**"，不外推到"应用层停摆"。

---

## 5. H3 的修订

你的拆分是对的，我按证据强度重排（并按这次核对再收紧两处表述）：

| 命题 | 内容 | 强度 | 说明 |
|---|---|---|---|
| **H3a** | AP 缺 `qcom,protection-domain` → 不登记任何 PD 订阅 → 收不到 PD UP | **强**（代码结构确定） | 精确说法：`apr_probe` 无条件 `pdr_handle_alloc`，但 `of_apr_add_pd_lookups()` 只遍历**带属性**的子节点，没有属性就 0 条 lookup；且 `of_register_apr_devices()` 在 `svc_path==NULL` 时对无属性节点直接注册，所以这几个服务在 1.1 s 就建了 device，不会等 PD |
| **H3b** | 因此 ADSP 侧 audio_pd 未进 UP，AFE 静默丢包 | **待验** | 现有观测无法区分"DSP 音频服务未起"与"DSP 整体不处理 IPC"；而且 AP 侧没有订阅者，本身不等于 DSP 内部 PD 没启动 |
| **H4** | DSP 应用层在 1.17 s 后停摆/挂死 | **不能排除，也未被证实** | 支持它的只有"不主动回话"；但启动期它主动发过 HELLO/NEW_SERVER，且每次重启行为一致，也可能是"启动完成后只按需应答而我们的问法不对" |

关键点：H3b 解释不了"DSP 名字服务不应答"，因为它只涉及音频域；但 H4 现在也只是一条
未证实的可能。两者的区分不能靠"沉默"这类负证据，只能靠**正面链路上每一环是否出现**
（见 `docs/v72b-preflight-audit.md` §5 的按环判读表）。

---

## 6. v72b 设计（据此修订，仍不刷机）

| 项 | 取值 | 相对 v72a1b 的变化 |
|---|---|---|
| 内核基线 | v72a1b | 不变 |
| HELLO | **降为 1 次**（+3 s） | 已证无效，只留对照点 |
| RX 观测 | 保留，并**解码 NEW_SERVER**：打印 `service/instance/node/port` | 新增；这次靠 ns 缓存拿到，下次要能从线上直接读出 |
| RX 观测 | 前 8 个包额外 dump 原始 hex（≤64 B） | 新增；避免再次"只能靠推" |
| PDR 观测 | `pdr_interface.c` 增加 `pr_info`：handle_alloc / add_lookup / 注册成功 / 每次 indication 的 state | 新增；`pdr_ind_cb` 已有 `pr_info`，补注册路径 |
| DTB | v71 那份（4 × `qcom,protection-domain`） | 变化点（唯一变量） |
| 音频树 | 冻结（`q6afe.c` 保持 v70 状态） | 不变 |

判读矩阵（完整版已按"五环逐环"重写，见 `docs/v72b-preflight-audit.md` §5；这里只留骨架）：

| 观测 | 结论 |
|---|---|
| 出现 `PDR: …` 且 `Indication … state: 0x1fffffff` | PD UP（`0xfffffff` 才是 DOWN，别读错） |
| register listener 无报错、`Adding APR/GPR dev` 推迟出现 | 订阅成功且应答里 `curr_state` 已是 UP（比 indication 更早的信号） |
| 注册成功但无任何状态 | 查 DSP 侧 audio_pd 为何不上报 |
| 无任何 `PDR:` 行 | 先查 DTS 属性是否加在 apr 节点的直接子节点上 |

四条纪律（这一轮补的）：

1. `state UP` **不代表** vote 会成功；`没有 indication` **也不代表** DSP 内部 audio_pd 没起——
   `register_listener` 应答里的 `curr_state` 同样能说明，只是不直接可见。
2. 负证据（沉默、不应答、没报错）一律只能用来**排除观测手段**，不能用来证实机制。
   本轮的教训是：v70 判"ADSP 零服务"、v72a1 判"HELLO 被广播忽略"，两次都是负证据读错。
3. 本轮不同时动 AFE vote / SoundWire pinctrl / WCD938x，否则任何变化都无法归因。
4. 不要把 v72a1b 与 v72b 的所有日志差异都归到 DTB 上：HELLO 次数、NEW_SERVER 解码、
   hexdump、PDR 打印四项同时变了（清单见 preflight 文档 §2）。

---

## 7. 复现命令

```bash
# 修好的探针（QMI 头 7 字节 + 通配 lookup + direct 模式）
./qp9 look 1 0 0          # 列出内核 ns 全表（node 1 = 本地）
./qp9 look 5 4 3          # 直询 DSP ns（当前 0 应答；键的语义存疑，见 §4 第 2 条）
./qp9 avs/audio direct    # 直连 pd-mapper 取域列表
```

---

## 8. 修订记录（按用户复核意见）

| # | 原表述 | 修订后 | 依据 |
|---|---|---|---|
| 1 | "9 条服务记录"混用 | **8 个 ADSP 服务（node 5）+ 1 个 AP 本地 pd-mapper（node 1）** | 复核意见 §二.1 |
| 2 | "jiffies 速率偏慢 2.4%，实际 tick 244 Hz" | **定时器轮盘 level 1 桶宽 64 jiffies 的上取整**，2500→2560 jiffies = 10.24 s；量化上限 256 ms，非时钟误差 | `kernel/time/timer.c` 的 `LVL_*` 与 `calc_index()` |
| 3 | "8 个服务不含音频" | **不含 APR 音频服务，但含 audio_pd 的 servreg notifier**（`0x42/0x4a01` = inst 74, ver 1） | `qmi_interface.c` 的 `version \| instance<<8` 打包 |
| 4 | "DSP 对 HELLO/LOOKUP 零应答 → H4 升首要" | NEW_LOOKUP 的键与目的地址未核实，**不能单独作为 H4 证据**；H4 降为"不能排除、未被证实" | 复核意见 §二.3 |
| 5 | SSCTL 归入 H4 证据 | **独立问题**，先查固件是否应有该服务、是否走 QRTR、shutdown 走哪条通道 | 复核意见 §二.2 |
| 6 | "10.24 s 与 jiffies 速率有关"（保留但无依据） | 补上源码级依据与可执行的独立测量方法（arch_timer 计数） | 复核意见 §二.4 |
