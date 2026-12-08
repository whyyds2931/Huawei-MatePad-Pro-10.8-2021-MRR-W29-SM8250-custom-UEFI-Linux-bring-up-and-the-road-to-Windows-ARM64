# v70：LPASS Vote 协议最小修复

> 目标：只修 `q6afe` 的 LPASS clock vote 响应解析，不碰 DTS、SoundWire、WCD938x、AW88262、AFE readiness、SSR。

## 1. 基线选择（为什么不是 v57 配方）

| 项 | 取值 | 理由 |
|---|---|---|
| 内核源码 | `7.2.0` @ `71f4068cb`，`sound/soc/qcom` 恢复纯净上游 | 这就是 v61 内核的构建基线；分支 `v70-q6afe-vote` 从该提交拉出 |
| 内核 config | `out/stable-v1/kernel.config`（v61 原配置） | 启动回归可与 v61 逐项对比 |
| 补丁 | `0001/0005/0006/0007`（电池、simpledrm/sysfb）+ `0015` | 常驻补丁里没有任何音频改动；TDM/routing/mrr-kona 全部不进入 |
| DTB | v57 原始二进制 | **唯一**启用了 `rx/tx/va` 三个宏的 DT，宏驱动 probe 时才会发 LPASS vote |

关键事实（已用 dtc 反编译确认）：

- v57 DTB：`rxmacro@3200000` / `txmacro@3220000` / `codec@3370000`（va macro）均 `okay`；
- v57 DTB **没有 sound card 节点**（无 `qcom,*sndcard` 兼容串）→ 机器驱动在启动时不会绑定，
  因此 v70 即使沿用 v61 的 `CONFIG_SND_SOC_SM8250=y` 也不会重演 v48 的“内建音频卡死”；
- v60 DTB（v61 使用）：上述三个宏全部 `disabled` → 音频路径不可达，不能用于验证 vote。

`CONFIG_SND_SOC_MRR_KONA=y` 在 v70 里会被 `olddefconfig` 丢弃（不带入 mrr-kona 源码）。
这不影响运行行为：v57 DTB 没有该机器驱动的节点，v61 内核里它同样从未 probe 过。
差异记录在 `out/candidate-v70-q6afe-vote/kernel.config.diff`。

## 2. 补丁内容（`patches/0015-q6afe-vote-response.patch`）

对齐上游 `f3c7bee984aa`（Val Packett，`Reviewed-by: Srinivas Kandagatla`，已并入 for-7.4）：

1. `struct q6afe` 增加 `uint32_t vote_result`；
2. `q6afe_callback` 把 `res = data->payload` 移入 `APR_BASIC_RSP_RESULT` 分支
   （与上游一致），专用 vote 应答分支改为按 **单个 u32** 解析：
   - `payload_size < 4`：打印实际长度，`vote_result = 0`，`status = 1`（正数，
     使 `afe_apr_send_pkt` 的 `status > 0` 判定立即返回 `-EINVAL`，不让调用者干等 3 秒）；
   - 否则 `memcpy` 取出 u32 存入 `vote_result`，`status = 0`；
3. `q6afe_vote_lpass_core_hw`：`client_handle` 空指针返回 `-EINVAL`，进门先清零，
   成功时回写 `afe->vote_result`（上游的 `else` 写法）。

**未包含**（按评审意见暂缓）：

- ADSP readiness 门（v69 `0013`，即 RCU stall 的嫌疑来源）；
- `APR_BASIC_RSP_RESULT` 里新增 vote 拒绝分支（未经证实，且可能重复唤醒 / 覆盖 `afe->result`）；
- SSR 清理与重建、token 匹配、DTS / SoundWire / WCD938x / AW88262 任何改动。

## 3. 验收判读

串口（务必**先接串口再刷机**）按顺序看：

| 现象 | 判读 |
|---|---|
| 无 `AFE failed to vote (3)`、无 `Failed to prepare clk 'core': -110` | 类型混淆即根因，vote 已拿到 client_handle |
| 仍是失败，但**没有 3 秒间隔**且打印出状态码 | 固件确实拒绝，按真实状态码查 LPASS 所有权，而不是继续猜 |
| 出现 `vote response too short (N bytes)` | 固件应答格式与上游假设不同，需要抓 APR 原始包长度 |
| 仍是 3 秒间隔的超时 | 固件根本不回应答 → 转 ADSP AFE 服务时序调查（不是 probe 轮询） |
| 出现 RCU stall | **单独分析**，不与 vote 协议混为一谈；v70 不含 readiness 门，若仍 stall 说明源头在别处 |

音频链路的预期边界：即使 vote 成功，**SoundWire / LPI pinctrl / ICC / VA macro 供电仍可能继续 deferred**，
那是 v71+ 的独立问题。

## 4. 构建结果（2026-11-16，WSL 全量构建 EXIT=0）

| 检查项 | 结果 |
|---|---|
| 分支 | `v70-q6afe-vote`，提交 `9814fb2a8`，父提交 `71f4068cb`（v61 内核基线） |
| config vs v61 | 仅 1 行差异：`CONFIG_SND_SOC_MRR_KONA=y` 被丢弃（未带入 mrr-kona 源码） |
| 编译告警 | 全库仅 2 条，均来自既有电池补丁 `qcom_fg.c` 的 `-Wmissing-prototypes`；q6afe 无告警 |
| 补丁已编入 | `vote response too short` 字符串在 v70 Image 中出现 1 次，v61 Image 中 0 次 |
| Image 尺寸 | 55,087,616 字节（与 v61 同尺寸，但 SHA256 不同：`3f945bfe…` vs `a8df2487…`） |
| 功放驱动 | `CONFIG_SND_SOC_AW882XX is not set`，未编入，`sound/soc/codecs/aw882xx_vendor/` 不参与构建 |
| 镜像审计 | recovery 96 MiB、vbmeta flags=2，包内 `DUALBOOT-SHA256SUMS` 自校验 OK |

## 5. 产物

- `out/candidate-v70-q6afe-vote/`：`Image-mrr-w29`、`.gz`、DTB、`kernel.config` + diff、补丁副本、`q6afe.c`、`SHA256SUMS`
- `out/dualboot-mrr-w29-v70/`：`recovery-mrr-w29.img`、`recovery_vbmeta-mrr-w29-unlocked.img`、
  `DUALBOOT-SHA256SUMS`、`DUALBOOT-MANIFEST.txt`
- 刷写：`scripts/flash-dualboot-recovery-v70.ps1`（默认干跑，`-ConfirmFlash` 才写）
- 回滚：`out/dualboot-mrr-w29-v61/`（recovery `8f90b669...`）

## 6. 真机验证结果（2026-11-16 20:0x，已刷入并启动到诊断 shell）

### 6.1 启动与回归：通过

```
Linux (none) 7.2.0-g71f4068cb254-dirty #30 SMP PREEMPT Mon Nov 16 12:50:47 CST 2026 aarch64
MRR-W29#
```

- **没有 RCU stall**，直接进入诊断 shell。v70 与 v69 的唯一差异就是去掉了 0013 的 readiness 门
  → 反证 v69 的 stall 来自那个门，**不是 vote 补丁引入的**。
- 串口经由平板自带的 USB gadget（`VID_0525:PID_A4A7`，COM27 @115200）采集，采集工具为
  `scripts/capture-serial.ps1` / `scripts/serial-run.ps1`（用系统内置 SerialPort，无需 pyserial）。
- 完整 dmesg 622 行已存 `logs/dmesg-v70-full.txt`。

### 6.2 Vote 依然失败，但失败形态改变了

```
[    4.319811] qcom-q6afe aprsvc:service:4:4: AFE failed to vote (3)     ← 每 3.328 s 一次，共 20 次
[   67.552461] qcom-q6afe aprsvc:service:4:4: AFE failed to vote (3)
[   67.656160] va_macro 3370000.codec: Failed to enable va macro clock
[   67.656331] va_macro 3370000.codec: probe with driver va_macro failed with error -110
[   67.698496]   No soundcards found.
```

关键判读：

| 观察 | 含义 |
|---|---|
| 20 次全部间隔 3.328 s（= `TIMEOUT_MS` 3000 ms + 开销） | 每次都是**等满 3 秒超时**，不是被拒绝 |
| **没有** `vote response too short (N bytes)` | 4 字节解析分支从未执行 → 没有 payload 应答 |
| **没有** `Unknown cmd 0x100f4` | basic-rsp 分支也没收到 vote 的拒绝应答 |
| **没有** `cmd = 0x... returned error` / `APR:` 任何一行 | APR 层没有丢弃过包 |
| `/proc/asound/cards` → `--- no soundcards ---` | 宏未起来，声卡不存在 |

**结论：上游 f3c7bee984aa 修的类型混淆在本机根本未被触发——DSP 对 `0x100f4` 一个应答都不发。**
上游修复本身正确（已进 7.4 / 6.18 回移），但它不是这台设备的瓶颈。

### 6.3 报文格式差异已排除

| 项 | 主线 v70 | 厂商 techpack |
|---|---|---|
| 请求 opcode | `0x000100f4` | `0x000100f4`（`q6afe-v2.h:515`） |
| 应答 opcode | `0x000100f5` | `0x000100f5`（`q6afe-v2.h:525`） |
| 结构 | `hw_block_id` + `client_name[8]`，`__packed` | 完全相同（`q6afe-v2.h:517-523`） |
| hdr | `token = hw_block_id`、`src/dest_port = 0` | 完全相同（`q6afe.c:11378-11386`） |

发出去的字节与华为自己内核发出的字节一致 → **不是报文构造问题**。
厂商唯一多一步 `afe_q6_interface_prepare()`，读源码确认它只是 `apr_register("ADSP","AFE",...)`，
不是就绪等待，也不是差异点。

### 6.4 决定性新证据：APR 的 RX 方向是死的

```
# /proc/interrupts（uptime 672 s）
163:  85  0 ... ipcc  196608 Edge  glink-smem
```

- `glink-smem` 中断**自开机后始终 85 次，672 秒内零增长** → DSP 在启动握手后不再向 AP 发任何数据。
- `/sys/bus/rpmsg/devices` 通道齐全且已绑定：`apr_audio_svc → qcom,apr`、`IPCRTR → qcom_smd_qrtr`。
- ADSP 本身正常：`remoteproc0: remote processor adsp is now up`（0.75 s），
  APR 服务 4:3 / 4:4 / 4:7 / 4:8 在 0.89~1.04 s 全部注册。
- 因此：**TX 通、RX 静默**，DSP 是"收得下、不回话"。

### 6.5 这条链解释了当初为什么要删保护域

主线 `apr.c` 的两条注册路径：

- 服务节点**带** `qcom,protection-domain` → 先 `pdr_add_lookup()`，等 PDR 报告该保护域 UP
  才 `of_register_apr_devices(dev, svc_path)`；
- 服务节点**不带** → `apr_probe()` 时立刻注册（`of_register_apr_devices(dev, NULL)`）。

实测事实：

1. v57 DTB 里 `protection-domain` 出现次数 = **0**；
2. 删除动作在 `dts/sm8250-huawei-mrr-w29-gpu-audio.dts:52-66`，注释写明"原厂 ADSP 不发布
   通用 SM8250 DT 期望的 PDR 服务定位路径，不删则 APR 永远等不到"；
3. 但 ADSP 固件里 **`servreg` 出现 6 次、`avs/audio` 1 次、`msm/adsp` 2 次** → 华为固件**确实带 ServReg**；
4. 厂商侧保护域路径正是 `service_name = "avs/audio"`、QMI client `audio_pdr_adsp`（`techpack/audio/dsp/audio_pdr.c:12-15`）；
5. 厂商 kona.dtsi 的 ADSP glink-edge 下除了 `apr_audio_svc`，还声明了 **`IPCRTR` 和 `glink_ssr`**；
   主线 sm8250.dtsi 只有 `apr` + `fastrpc`。

推论（待验证）：当前配置跳过了 PDR 注册 → AP 从未向 ADSP 的 ServReg 登记 → 音频保护域没有
"客户端已 attach" 状态 → DSP 的 AFE 服务收到命令但**静默丢弃**。这同时解释了
"为什么 vote / set params / LPASS clock 全部只超时、从无真实错误码"。

### 6.6 连带观察（不属本次范围，记录备查）

- 服务注册被跳过后，**boot 被拉长到 67.7 s**：20 次 vote 各 3 秒。任何后续实验都要预着这 63 秒。
- `3200000.rxmacro` / `3220000.txmacro` deferred：`wait for supplier /soc@0/pinctrl@33c0000/rx-swr-active-state`
  → `lpass_tlmm`（LPI pinctrl）驱动**根本没 probe**，dmesg 里连一行都没有。这是 SoundWire 的独立阻塞点。
- `884000.i2c` / `888000.i2c` deferred：`geni_i2c: Failed to get 'qup-core' ICC path`（已知 DT 缺 interconnect）。
- `q6core_is_adsp_ready()` 在本机不可靠：它靠 `AVCS_CMD_ADSP_EVENT_GET_STATE` 要应答，而 RX 静默 → 永远 false。
  这也是 v69 那个门把 boot 拖死 66 秒的原因。

### 6.7 下一步（v71 建议）

单变量：**只恢复 `qcom,protection-domain`**（删掉 `dts/sm8250-huawei-mrr-w29-gpu-audio.dts:52-66` 那段
delete-property），内核沿用 v70 不改。

判读方式很干净：

| 现象 | 结论 |
|---|---|
| dmesg 里 `Adding APR/GPR dev: aprsvc:service:4:4` 出现在 PD 唤醒之后，且 vote 不再超时 | PD attach 就是缺的那一环 |
| 服务节点**始终不出现**（apr 设备没建） | PDR/ServReg 握手失败 → 转查 QRTR（`qcom_smd_qrtr` 是否发出 ServReg 请求、DSP 是否应答） |
| 服务出现但 vote 仍超时 | PD 不是原因 → 回到 AFE 服务内部前置条件（校准 / ACDB 或华为私有 opcode 扩展） |

### 6.8 后续（2026-11-16 20:0x，v71 预构建审计结果）

v71 的 DTS 已构建但**未刷机**。构建前的运行时审计推翻了 6.5 的“推论”：
PDR 根本走不到“登记成功但 DSP 丢弃”那一步——ADSP 侧 QRTR **一个服务都不对外发布**。

证据（`tools/qrtr-probe/qrtrprobe.c`，只读探针，经串口推送执行）：

- 内核 nameserver 扫描 service 1..0x60：**0 个服务**；
- 向远端 nameserver 广播 `NEW_LOOKUP(0x40,1)`：**无应答**；直连 node 2/3：`ECONNRESET`；
- `glink-smem` 中断自启动起恒为 85，说明 ADSP 启动后未再发过任何包；
- `echo stop/start > /sys/class/remoteproc/remoteproc0/state` 干净重启 ADSP 后
  glink 中断 85→206、6 个通道重新公告，但 QRTR 仍然 0 个服务；
- 重启时 `qcom_q6v5_pas: timeout waiting for shutdown response`，且通道里没有 `glink_ssr`。

即：**ADSP 只跑到 glink 通道层，QRTR/ServReg/sysmon 都没进入工作态**。
详见 `docs/v71-protection-domain.md`（含协议一致性对照表与 v71 判读表）。
