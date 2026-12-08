# v71：恢复 ADSP 音频保护域（诊断构建，未刷机）

> 目标：只验证一件事——把 `qcom,protection-domain` 放回四个 APR 服务节点后，主线 APR 是否会在
> PD（保护域）进入 UP 之后才注册 `service@3/4/7/8`，从而让 q6afe 在“PD 已 attach”的前提下与
> DSP 通信。内核保持 v70 不变，DTS 只加 4 个属性，**不刷机**。

## 0. 结论速览

| 项目 | 结果 |
|---|---|
| v70 启动回归 | 正常进 `MRR-W29#`，无 RCU stall（见 `logs/dmesg-v70-full.txt`） |
| 主线 PDR 与厂商 ServReg 协议 | **一致**（服务 0x40 / v1 / inst 1 / 0x20、0x21，结构体逐字段相同） |
| ADSP 侧 QRTR 服务 | **一个都没有**：内核 ns 0 个服务，广播 lookup 无人应答 |
| ADSP 干净重启后的 QRTR | 仍然 0 个服务（glink 中断 85→206，说明通道层活着） |
| APR 服务注册时序 | 恢复 PD 后**应当**不再有 `Adding APR/GPR dev`；这正是 v71 的判读点 |
| v71 预期 | 很可能“无任何 APR 设备、无 AFE vote、可正常启动”——这是**阴性但有效**的结论 |

因此 v71 的价值不是“修好音频”，而是把“APR 与 DSP 通信失败”这个现象，钉死到
“ADSP 侧 ServReg/QRTR 根本没有对外暴露”这一层，避免继续在 q6afe/WCD938x/AW88262 上试错。

---

## 1. 构建前审计（三项）

### 1.1 PDR / ServReg 客户端是否真能对接华为固件

对照两份实现：

| 项目 | 主线 `drivers/soc/qcom/pdr_interface.c` + `qcom_pdr_msg.c` | 厂商 4.19 `drivers/soc/qcom/service-locator.c` + `service-notifier.c` |
|---|---|---|
| 传输 | QMI over `AF_QIPCRTR` | 同 |
| 定位服务 | `QMI_SERVICE_ID_SERVREG_LOC` = **0x40**，version **1**，instance **1** | `SERVREG_LOC_SERVICE_ID_V01` = **0x40**，`SERVREG_LOC_SERVICE_VERS_V01` = **1**，instance **1** |
| 取域列表 | `SERVREG_GET_DOMAIN_LIST_REQ` = **0x21** | `QMI_SERVREG_LOC_GET_DOMAIN_LIST_REQ_V01` = **0x21** |
| 注册监听 | `SERVREG_REGISTER_LISTENER_REQ` = **0x20** | `QMI_SERVREG_NOTIF_REGISTER_LISTENER_REQ_V01` = **0x20** |
| 请求体 | `char service_name[65]` + 可选 `u32 domain_offset` (TLV 0x01 / 0x10) | 同字段、同 TLV |
| 响应体 | `resp(0x02)` + `total_domains(0x10)` + `db_rev(0x11)` + `domain_list(0x12)`，元素 `name[65]+valid+data+instance` | 同结构（`qmi_servreg_loc_*_msg_v01`） |
| 服务名 | DTS 中 `"avs/audio"` | `techpack/audio/dsp/audio_pdr.c` 中 `service_name = "avs/audio"`，client `audio_pdr_adsp` |

结论：**不是协议不兼容**。主线 PDR 就是厂商 `service-locator` 的重写版，字段与时序一致；
厂商侧 audio 也确实是靠 PDR（`audio_pdr.c` → `LOCATOR_UP` → `AUDIO_PDR_FRAMEWORK_UP`）才初始化音频。
所以“恢复 `qcom,protection-domain`”这个方向本身没有协议层障碍。

同时注意一个易混点：本机内核里 `qcom_pd_mapper` 会把自己注册成 **AP 侧** ServReg locator
（本地 node 1、端口 0x4001）。它是给 DSP 反查 AP 域用的，**不是** PDR 需要的 ADSP locator。
审计中向它发 `GET_DOMAIN_LIST` 会得到内核日志 `qmi_decode: Inval element info`，
不要把这个当成本机 PDR 的失败证据。

### 1.2 QRTR / IPCRTR 是否真的在跑（运行时证据）

新增只读探针 `tools/qrtr-probe/qrtrprobe.c`（静态 aarch64，串口推送到 `/run`，不写设备）：

1. `[A]` 向内核 nameserver 扫描 service 1..0x60 / instance 1；
2. `[B0]` 向所有远端节点广播 `HELLO`；
3. `[B]` 向所有远端 nameserver 广播 `NEW_LOOKUP(0x40, 1)`；
4. `[C]` 对发现的 locator 发 `GET_DOMAIN_LIST("avs/audio")`，并打印原始 TLV。

在 v70（当前运行版本）上的实测：

```
[A] in-kernel ns scan, service 1..0x60 instance 1
  A: 0 service(s) known to the in-kernel nameserver
[B0] broadcast HELLO
  <- ctrl cmd=2            (只有内核 ns 自己的回环 HELLO，字段全 0)
[B] broadcast lookup 0x40/inst 1
  B: 没有 locator 应答
[C] 直连 node=2 / node=3 → sendto: Connection reset by peer（QRTR 核心不认识该节点）
```

旁证：

| 观测 | 含义 |
|---|---|
| `/sys/bus/rpmsg/devices/` 有 `IPCRTR` 且 `driver -> qcom_smd_qrtr` | QRTR 传输层**已**绑定 |
| `glink-smem` 中断在 672 s、1900 s 恒为 **85** | 启动后 ADSP 再没发过任何包（APR 应答、QRTR 公告都没有） |
| `echo stop/start > /sys/class/remoteproc/remoteproc0/state` 干净重启 ADSP 后，中断 85 → **206** | glink 通道重新握手，ADSP 确实重启并公告了 6 个通道 |
| 重启后重跑探针，A/B 仍为 0 | **不是**启动竞态、不是“公告丢了”，是 ADSP 侧服务没起来 |
| `qcom_q6v5_pas: timeout waiting for shutdown response` | stop 时 ADSP 连 sysmon 关机应答都没有 |
| 公告的通道里没有 `glink_ssr`（厂商 DT 有） | ADSP 的 SSR/服务框架同样没进入工作态 |

通道清单（干净重启后）：`IPCRTR`、`LOOPBACK_CTL_LPASS`、`apr_audio_svc`、
`fastrpcglink-apps-dsp`、`mhi_sat`、`pcie_drv`、`rpmsg_ctrl.0.0`。

由此可判定：**ADSP 的 glink 通道层活着，但 QRTR/ServReg 层没有任何服务对外可见**。
这同时解释了 v70 的 `AFE failed to vote (3)`（每 3.3 s 一次、20 次、无任何 APR 应答报文）：
不是响应解析 bug，而是对端根本没有回应。

### 1.3 APR 服务注册时序（源码推演，v71 的判读依据）

`drivers/soc/qcom/apr.c`：

- `apr_probe()` → `of_apr_add_pd_lookups()` 为每个带 `qcom,protection-domain` 的子节点建 PDR lookup；
  然后 `of_register_apr_devices(dev, NULL)` **只注册没有 PD 属性的服务**；
- `apr_pd_status(SERVREG_SERVICE_STATE_UP, path)` → `of_register_apr_devices(dev, path)`
  注册匹配 `service_path` 的服务；`DOWN` 时反向注销。

v57/v70 DTB 删掉了 PD 属性，所以 0.896 s 就出现 `Adding APR/GPR dev: aprsvc:service:4:3/4:4`、
1.03 s 出现 `4:7`、1.04 s 出现 `4:8`——**注册是本地完成的，与 DSP 是否应答无关**。
v71 恢复属性后，这四行**不应该**在启动早期出现；只有 PDR 报 UP 之后才可能出现。

---

## 2. v71 的实际改动

| 项 | 值 |
|---|---|
| 内核 | `out/candidate-v70-q6afe-vote/Image-mrr-w29`，**逐字节复用**（`3f945bfe…`），未重编译 |
| 配置 | 沿用 v70 `kernel.config` |
| DTB | `out/candidate-v71-pd/sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb`（`8abdbd8f…`） |
| DTB 来源 | 以 **v57 二进制**为基（`fe91ec2f…`），反编译后仅插入 4 个属性再编译回去 |
| 差异 | 与 v57 反编译结果 diff：**仅 4 行新增**，全部是 `qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd";` |

为什么用“反编译 v57 二进制再插属性”，而不是从现有 DTS 源码重编：当前 DTS 源码在 v57 之后
又多出两处 `regulator-always-on`（ldo13/ldo16）。从源码重编会引入这两个与实验无关的变量，
所以 v71 严格只改这 4 行。

## 3. 产物

| 路径 | 内容 |
|---|---|
| `out/candidate-v71-pd/` | `Image-mrr-w29`、`.gz`、v71 DTB、`kernel.config`、`0015` 补丁副本、`STATUS.txt`、`SHA256SUMS.code` |
| `out/dualboot-mrr-w29-v71/` | `recovery-mrr-w29.img`（`93afe2a4…`）、`recovery_vbmeta-mrr-w29-unlocked.img`（`fa71290a…`）、`DUALBOOT-SHA256SUMS`、`DUALBOOT-MANIFEST.txt`、`V71-STATUS.txt` |
| 构建脚本 | `scripts/build-candidate-v71-pd.sh`、`scripts/build-dualboot-recovery-v71.sh` |
| 刷写脚本 | `scripts/flash-dualboot-recovery-v71.ps1`（默认干跑，`-ConfirmFlash` 才写） |
| 探针 | `tools/qrtr-probe/qrtrprobe.c`（aarch64 静态，串口推送 `/run` 后执行，只读） |
| 回滚 | `out/dualboot-mrr-w29-v61/`（recovery `8f90b669…`） |

## 4. 刷机后预期与判读

必须先接串口再刷（`scripts/capture-serial.ps1` / `serial-run.ps1`，COM27，115200）。

| 串口现象 | 判读 |
|---|---|
| 启动到 `MRR-W29#`，**没有** `Adding APR/GPR dev`，**没有** `AFE failed to vote` | 预期结果：APR 被 PD 门住，PDR 未 attach → 阻塞点在 ADSP 侧 QRTR/ServReg（见 §1.2） |
| 出现 `PDR: ... get domain list txn wait failed` 或 `register listener failed` | 主线的 PDR 客户端确实在跑，但 ADSP locator 不答 → 同上，且拿到了明确错误码 |
| 稍后出现 `Adding APR/GPR dev`，随后 q6afe probe 并重试 vote | PD 真的 UP 了 → v70 的 vote 修复才第一次真正被测到，重点看是否有真实状态码 |
| 出现 `qmi_decode` / `failed to decode incoming message` | 先区分是 AP 侧 `qcom_pd_mapper` 还是 ADSP 应答，别混为一谈 |
| RCU stall 或卡屏 | 与 v70 结果矛盾，先单独查启动回归，不要再往下推音频 |

## 5. 下一步建议（按优先级）

1. **先把 ADSP 侧服务弄活**：QRTR、ServReg、glink_ssr 全部无声，说明 ADSP 只跑到了通道层。
   可查方向：ADSP 固件是否要求 AP 侧 `glink_ssr` / `subsys_notify` 握手；`qcom,sysmon` 节点是否需要补；
   以及华为 ADSP 镜像是否依赖 bootloader 侧配置（我们是 handover，不是自己冷启）。
2. **再验证 PDR/PD attach**（v71 就是这一步）。
3. 之后才是 LPASS vote 是否拿到真实应答（v70 的补丁已经就位，等对端开口）。
4. 再往后：`lpass_tlmm`（pinctrl@33c0000）不 probe、884000/888000 i2c 缺 `qup-core` ICC、
   SoundWire deferred、WCD938x、AW88262。

## 6. 附：探针复现步骤

```bash
# Windows 侧
python scripts/serial-push.py --port COM27 \
  --source tools/qrtr-probe/qrtrprobe.gz --destination /run/qrtrprobe.gz

# 设备侧（串口）
cd /run && gzip -dc qrtrprobe.gz > qp && chmod +x qp && ./qp avs/audio
```

编译：`aarch64-linux-gnu-gcc -static -Os -s -o qrtrprobe qrtrprobe.c`（需要 `<linux/qrtr.h>`）。
