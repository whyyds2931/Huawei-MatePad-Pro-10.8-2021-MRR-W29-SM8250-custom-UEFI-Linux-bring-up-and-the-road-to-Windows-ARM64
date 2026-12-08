# MRR-W29 v70：Q6AFE 源码审计与最小修复

审计日期：2026-11-16　基线：v61（stable-kernel + 禁音频 DT）
内核树：`linux/`（postmarketOS sm8250 7.2.0 fork），审计时 `git status` 干净
约束：本报告只做审计，未改 DTS / SoundWire / WCD938x / AW88262，未改内核树，未构建、未刷机。

---

## 0. 结论摘要

1. 当前 `q6afe.c` **没有**合入上游补丁 `fix clk vote response type mismatch`（全树 `vote_result` 出现次数为 0）。
2. 上游补丁描述的故障日志与 v57/v68 真机日志**完全同型**：`AFE failed to vote (3)` 紧跟 `Failed to prepare clk 'core'`。
3. 该缺陷是**类型混淆**：vote 成功应答的 payload 是**单个 u32（client_handle）**，当前代码按 `struct aprv2_ibasic_rsp_result_t`（8 字节）解释，`res->status` 属于越界读。
4. 第二个独立缺陷：`q6afe_vote_lpass_core_hw()` **从不写 `*client_handle`**，导致 clk 层的 `handle` 永远是 0，后续 devote 携带无效句柄，LPASS 块引用永不释放。
5. 第三个缺陷：vote 被拒绝时若以 `APR_BASIC_RSP_RESULT` 形式返回，当前分支落到 `default: Unknown cmd 0x100f4`，waiter 不被唤醒 → 盲等 3 s → `-110`，真实状态码丢失。
6. `q6afe_probe()` 没有任何 readiness 等待；ADSP 就绪与否全靠"运气 + APR 超时"。**但 v69 证明在 probe 里加阻塞式 readiness 检查会毁掉启动，因此 v70 不加。**
7. v70 的最小补丁只修**应答解析与句柄传递**，不含任何就绪检查、轮询、等待、吞错。补丁见 `patches/0014-q6afe-vote-response-v70.patch`，`git apply --check` 通过。

---

## A. 当前代码问题清单

| # | 位置 | 问题 | 后果 | 证据 |
|---|---|---|---|---|
| A1 | `q6afe.c:1003-1007` | vote 应答按 `aprv2_ibasic_rsp_result_t` 解释，`res->status` 读到 payload 之外的 4 字节 | 结果取决于相邻内存，vote **随机**成功/失败；上游称"多数情况靠运气被当成 0" | `apr.h:44-47` 该结构为 8 字节；厂商 `techpack/audio/dsp/q6afe.c:1060-1074` 明确 `payload[0]` 即句柄 |
| A2 | `q6afe.c:1870-1905` | `uint32_t *client_handle` 形参**从未被写入** | `q6dsp-lpass-clocks.c:92` 的 `clk->handle` 永远为 0 → `q6afe.c:1859` devote 发送 `client_handle = 0` | 全函数体无 `*client_handle =` 赋值 |
| A3 | `q6afe.c:997-999` | `APR_BASIC_RSP_RESULT` 内层 switch 不处理 `0x100f4/0x100f6` | 固件若以 basic-rsp 拒绝，waiter 不唤醒 → 3 s 超时 → `-110`，**真实 DSP 状态码被丢弃** | 内层 case 只有 SET_PARAM/DEVICE_START/STOP；`default` 仅打印 |
| A4 | `q6afe.c:971-973` | `if (!data->payload_size) return 0;` 在任何 opcode 判断之前 | 空 payload 的 vote 应答被静默丢弃 → 同上 3 s 超时（无法区分"没应答"与"应答了但无 payload"） | 上游补丁也保留此行，但未处理 vote 场景 |
| A5 | `q6afe.c:1907-1930` | `q6afe_probe()` 无 ADSP/AFE 服务就绪判断 | 服务一出现就 probe，vote 可能落在 DSP 音频镜像未就绪窗口 | 厂商在 vote 前调用 `afe_q6_interface_prepare()`（`techpack/audio/dsp/q6afe.c:11347`） |
| A6 | `q6afe.c:1916` | `q6core_get_svc_api_info()` 在 `g_core == NULL` 时返回 **0** 且不填 `ainfo` | 服务版本信息静默为零；本树 `afe->ainfo` 未被使用，故暂无功能影响，但失去厂商那套"按版本选报文"的能力 | `q6core.c:253-254` |
| A7 | `q6afe.c` 全文 | **没有任何 SSR / APR reset / remove 处理** | SSR 后 `port_list`、`afe->result`、vote 句柄全部是陈旧状态；重新初始化逻辑不存在 | `grep -n "ssr\|apr_reset"` 在 q6afe.c 无结果 |
| A8 | `q6afe.c:1835-1868` | devote 直接 `apr_send_pkt`，不持 `afe->lock`、不等应答、不校验状态 | 代码层面可与 vote 交叉；实际被 clk core 的 `prepare_lock` 串行化，风险降为理论值 | `clk-c...`：`clk_prepare()/clk_unprepare()` 全程持 `clk_prepare_lock`；vote 只能由 clk ops 触发 |
| A9 | `q6afe.c:1893` | `strscpy(vote_cfg->client_name, ..., sizeof(char[8]))` 截断 `"LPASS_HW_MACRO"` 等名字 | 与厂商 `sizeof(client_name)` 语义一致，**不是缺陷**，仅记录 | 结构体 `client_name[8]` |

### 关于 A8 的结论

vote/devote 的唯一调用者是 `q6afe-clocks.c` → `q6dsp-lpass-clocks.c` 的 `clk_ops.prepare/unprepare`。
内核 clk 框架对 `prepare/unprepare` 加**全局 `clk_prepare_lock`**，因此同一时刻只可能有一个 vote 或 devote 在跑，**不存在并发覆盖**。
当前共享 `afe->result` 的设计因此可以保留，v70 不引入 token 匹配（避免为不存在的竞态增加状态与风险）。
若将来有非 clk 路径直接调用 vote，才需要拆分独立完成对象。

---

## B. 上游补丁适用性分析

补丁：`[PATCH RESEND v2] ASoC: qcom: qdsp6: q6afe: fix clk vote response type mismatch`
作者 Val Packett，2026-10-16，`Reviewed-by: Srinivas Kandagatla`，带 `Cc: stable`、`Fixes: 55e07531d922`。

### 它改了什么

```c
+ uint32_t vote_result;                     /* struct q6afe */

 case AFE_CMD_RSP_REMOTE_LPASS_CORE_HW_VOTE_REQUEST:
+        vote_res = data->payload;
         afe->result.opcode = hdr->opcode;
-        afe->result.status = res->status;
+        afe->result.status = 0;
+        afe->vote_result = *vote_res;
         wake_up(&afe->wait);
 
+ else
+        *client_handle = afe->vote_result;
```

### 适用性判断

| 判据 | 结论 |
|---|---|
| 症状是否一致 | **一致**。提交信息直接引用 `AFE failed to vote (3)` + `Failed to prepare clk 'core': -110`，与 v57/v68 日志同型 |
| 根因是否成立 | **成立**。`aprv2_ibasic_rsp_result_t` 为 8 字节，vote 应答只有 4 字节，`res->status` 必然越界 |
| 厂商实现是否印证 | **印证**。厂商 `q6afe.c:1060-1074`：`uint32_t *payload = data->payload; ... lpass_hw_core_client_hdl[data->token] = payload[0];` |
| 能否直接 cherry-pick | **不能**。本树 `q6afe.c` 已重构（`scoped_guard`、`__free(kfree)`、`data->payload_size` 为 `int`），行号/上下文不匹配；需要等价重写 |
| 是否足够 | **不足**。上游补丁不写 `*client_handle = 0`（失败时调用者拿到旧值）、不处理短 payload、不处理 basic-rsp 拒绝。v70 在它之上补这三点 |

### 与厂商行为的差异（v70 不跟的部分）

- 厂商有 `afe_q6_interface_prepare()` 就绪门 —— v70 **不加**（v69 已证明 probe 内阻塞等待会毁启动，见 E）。
- 厂商用独立 waitqueue + `atomic clk_state/clk_status`，超时是 `2 × TIMEOUT_MS` —— v70 **不加**（clk 串行化下共享完成对象够用）。
- 厂商按 `data->token` 存句柄表 —— v70 只存单个 `vote_result`（同样够用，理由同 A8）。

---

## C. AFE readiness 生命周期（当前实现 vs 应有状态）

当前实现没有任何状态机，等价于"transport 一出现就当成 ready"。

```
glink/APR transport up
        │
        ▼
apr bus 枚举 service@3/4 ──► q6core_probe(): 只分配 g_core，无就绪判断
        │
        ▼
q6afe_probe(): q6core_get_svc_api_info() 尽力而为（g_core 为空则静默返回 0）
        │       of_platform_populate() → q6afe-clocks / q6admd / q6asm
        ▼
任一子设备 probe ──► vote/devote ──► afe->lock ──► apr_send_pkt
        │                                            │
        │                                    应答到达? ──否──► wait_event_timeout(3000ms) ──► -110
        │                                            │
        │                                           是（4 字节 handle）
        │                                            │
        └────────────────────────────────────────────┴──► 当前：误读越界 status
                                                             v70：存 handle，status=0
```

关键事实：

- `q6core_is_adsp_ready()` 存在于 `q6core.c:301`，但**本树无任何调用者**。
- 它的语义很弱：只有固件对 `AVCS_CMD_ADSP_EVENT_GET_STATE` 明确回答"未就绪"时才返回 false；若固件不支持该命令（`APR_BASIC_RSP_RESULT + ADSP_EUNSUPPORTED`），它会**假定就绪**返回 true（`q6core.c:229-231`）。
- 因此即便调用它，也无法可靠区分"就绪"和"不支持查询"。
- 失败后的重初始化：**不存在**。SSR 之后没有 reset 回调，`port_list` 与 vote 句柄不会重建。

---

## D. Vote / Devote 请求响应时序（当前实现 vs 固件实际）

```
clk_prepare(handle)                                            [clk core: clk_prepare_lock 持有]
   └─ clk_vote_q6dsp_block()
        └─ q6afe_vote_lpass_core_hw(hw_block_id=3, "LPASS_HW_MACRO", &clk->handle)
             ├─ pkt.hdr.token   = hw_block_id (3)
             ├─ pkt.hdr.opcode  = 0x000100f4  (VOTE_REQUEST)
             ├─ payload         = { u32 hw_block_id; char client_name[8] }
             └─ afe_apr_send_pkt(rsp_opcode = 0x000100f5)
                  ├─ afe->result.opcode = 0; status = 0
                  ├─ apr_send_pkt
                  └─ wait_event_timeout(afe->wait, opcode == 0x100f5, 3000ms)

  固件应答（成功）：opcode = 0x000100f5, token = hw_block_id, payload = u32 client_handle
     └─ q6afe_callback
          ├─ 当前：afe->result.status = *(payload + 4)   ◄── 越界读（A1）
          └─ v70：vote_result = *(payload + 0); status = 0

  固件应答（拒绝）：opcode = APR_BASIC_RSP_RESULT, payload = { opcode=0x100f4, status=err }
     └─ q6afe_callback
          ├─ 当前：内层 switch 落 default → "Unknown cmd 0x100f4"，**不唤醒 waiter**（A3）
          │        └─ 3 s 后 -110，真实 err 丢失
          └─ v70：直接映射为 vote 失败，status = 真实 err → 立即返回 -EINVAL 并打印

  返回值
     ├─ 当前：成功时不写 *client_handle → clk->handle 恒为 0（A2）
     └─ v70：成功时 *client_handle = vote_result

clk_unprepare
   └─ clk_unvote_q6dsp_block()
        └─ q6afe_unvote_lpass_core_hw(hw_block_id, clk->handle)
             ├─ opcode = 0x000100f6 (DEVOTE_REQUEST), payload = { block_id, client_handle }
             └─ apr_send_pkt（不等待、不校验）
                  └─ handle 为 0 时固件无法匹配 → 引用泄漏（A2 的直接后果）
```

---

## E. v69 RCU Stall 根因分析（含对上一版结论的修正）

### 事实

| 项 | 值 | 来源 |
|---|---|---|
| 现象 | `rcu_preempt detected stalls`、`RCU GP kthread starved` | 用户真机拍照 |
| 触发时刻 | 约 21.5 s，`t=5253 jiffies` | 同上 |
| `CONFIG_HZ` | 250（5253/250 ≈ 21.0 s） | `candidate-v69/kernel.config:470` |
| `CONFIG_RCU_CPU_STALL_TIMEOUT` | 21 | 同上 11665 行 |
| `CONFIG_PREEMPT` / `PREEMPT_RCU` | y / y | 同上 110/140 行 |
| 两组变体 | v69a（禁音频 DT）、v69b（v57 原始 DTB）**都 stall** | 两次刷机 |
| 对照 | v57 内核 + v57 DTB（无 0013）能进 shell；`kernel.config` 与 v69 零差异 | 历史记录 + diff |

### 0013 在 probe 里到底加了什么

```c
	if (!q6core_is_adsp_ready()) {
		dev_warn(dev, "ADSP audio service not ready; deferring q6afe probe\n");
		return -EPROBE_DEFER;
	}
```

单次调用，无循环。所以**不是"补丁里写了死循环"**。

### 机制分析（分级）

**已确认**
- `q6core_is_adsp_ready()` 每次调用最多占用 3 s（`ADSP_STATE_READY_TIMEOUT_MS`），全程持 `g_core->lock`。
- 返回 false → `-EPROBE_DEFER` → 设备核心会在后续 probe 成功时**反复重试**，每次重新占用最多 3 s。
- 这段时间内 `g_core->lock` 被占用，任何调用 `q6core_get_svc_api_info()` 的驱动（q6admd/q6asm/q6afe 自身）都会被串行阻塞。

**已修正的旧结论**
- v69 失败当时我判断是"`for(;;)` 纯忙等导致 CPU 饥饿"。**这个说法站不住**：
  - 循环每次迭代都会进 `wait_event_timeout(100 ms)`，是**睡眠**而非空转；
  - 只有 `apr_send_pkt()` 立刻返回错误时才会退化为无 sleep 的紧循环；
  - 且 `CONFIG_PREEMPT=y` 下 3 s 的紧循环本身不足以造成 21 s 无静止态。
- 所以"忙等 → RCU stall"只能算**候选之一，未证实**。

**仍未证实（缺串口栈）**
三个候选，按可疑度排序：

1. **deferred-probe 反复重试 + `g_core->lock` 长时间占用**：多个音频子设备连续 probe，每个都可能被 3 s 阻塞，形成叠加的长时间不可中断等待链。
2. **`apr_send_pkt()` 在 ADSP 未就绪时立刻失败** → 循环退化为无 sleep 紧循环 → 叠加到 21 s。
3. v57 配方分支自身的问题（v60 时代"音频内核 + 禁音频 DT 必 stall"的先例），与 0013 无关。

### 结论

- **不能断言 0013 是 RCU stall 的唯一根因**，现有证据只能支持"它是唯一的功能性变量，且在 probe 引入了阻塞等待"。
- 但无论根因是哪一条，**结论一致：v70 不在 probe 里加任何就绪等待**。
- v70 同时提供了判别实验：若 v70（无 readiness 门）能启动，则门就是 stall 源；若 v70 仍 stall，则问题在 v57 配方分支，需回去查 v60 时代那条规律。

---

## F. 最小化 v70 补丁

文件：`patches/0014-q6afe-vote-response-v70.patch`（已 `git apply --check` 通过，内核树保持干净，未构建）

四处改动，全部集中在 `sound/soc/qcom/qdsp6/q6afe.c`：

1. `struct q6afe` 增加 `uint32_t vote_result;`
2. vote 应答分支：校验 `payload_size >= 4`，用 `memcpy` 取 u32，存 `vote_result`，`status = 0`；payload 过短则 `status = 1` 并 `dev_err` 报实际长度（**不静默、不假成功**）
3. `APR_BASIC_RSP_RESULT` 内层 switch 增加 `AFE_CMD_REMOTE_LPASS_CORE_HW_VOTE_REQUEST` 分支：映射为 vote 失败，`status = 真实 DSP 状态码`，立即唤醒 waiter
4. `q6afe_vote_lpass_core_hw()`：`client_handle` 空指针校验、进门先置 0、成功后回写 `vote_result`

### 约束自检

| 约束 | 状态 |
|---|---|
| 不修改 DTS | ✅ 只改一个 .c |
| 不修改 SoundWire / WCD938x / AW88262 | ✅ 未触及相关文件 |
| 不引入忙等 | ✅ 无循环、无 `udelay`/`cpu_relax`；等待仍是原有 `wait_event_timeout` |
| 不吞掉真实错误 | ✅ 拒绝路径把真实 `res->status` 透传给调用者 |
| 不把超时伪装成成功 | ✅ 短 payload 判失败；空 payload 仍走超时，不会变成 0 |
| 不覆盖 v61 | ✅ 只出候选包，v61 保持原样为回滚目标 |
| 不重复 v69 的错误 | ✅ 不含 `q6core_is_adsp_ready()`、不含 `-EPROBE_DEFER` |

### 已知未覆盖项（v71+ 再做）

- SSR 后重建（A7）：需要先有稳定的启动与声卡，才有意义。
- 就绪时序（A5）：等 v70 的数据告诉我们是"应答被误读"还是"应答根本没来"。
- SoundWire / LPI pinctrl、I2C ICC、VA macro 供电：属 DT 层，本轮不动。

---

## G. 编译测试与真机验收

### G1 离线构建（与 v57 同配方 + 0014）

```bash
cd /mnt/h/matepad-linux
bash scripts/build-audio-capture-v69.sh      # 需先把脚本里的补丁名改成 0014
bash scripts/build-dualboot-recovery-v69.sh  # 或复用 v70 脚本
```

前置检查（构建必须通过）：
- `git apply --check patches/0014-q6afe-vote-response-v70.patch` 干净；
- `validate-audio-v57.py` 通过（注意它禁止 q6afe.c 出现 `LPASS hardware vote` 字样，注释措辞需避开）；
- `modpost` 无未解析符号；
- 产出 `snd-soc-mrr-kona.ko` 复合模块。

### G2 真机验收（**先接串口**）

顺序不可颠倒：

1. 刷 v61 → 确认能停在诊断 shell（基线自检）。
2. 接串口（上次 COM27），确认能收到从 U-Boot 开始的完整启动日志。
3. 刷 v70（内核 + **v57 原始 DTB 二进制**，不要重编译），保持不自动进桌面。
4. shell 里手动 `/bin/load-kona-audio /run/mrr-kona-audio`。

### G3 判读表

| 串口现象 | 含义 | 下一步 |
|---|---|---|
| 启动到 shell，无 stall | readiness 门确为 v69 stall 源 | 继续看音频 |
| 仍 21 s RCU stall | stall 在 v57 配方分支，与 0014 无关 | 回查 v60 时代规律，另开单变量 |
| `AFE failed to vote` 不再出现，出现 `vote` 句柄相关 debug 且 `va_macro` 不再 -110 | 类型混淆确为根因 | 推进 SoundWire |
| 仍 `AFE failed to vote (3)`，但**间隔不再是 3 s**（立即返回） | 固件确实拒绝，且状态码被打印出来 | 按真实状态码查 LPASS 供电/时钟所有权 |
| 仍出现 3 s 间隔的超时 | 固件根本不回 vote 应答 | 转"就绪/服务注册"方向，用事件驱动（非 probe 轮询） |
| 出现 `vote response too short (N bytes)` | 应答 payload < 4 字节 | 记录 N，据此判断固件报文版本 |

### G4 回滚

任何异常：`.\scripts\flash-dualboot-recovery-v61.ps1 -ConfirmFlash`
（`out/dualboot-mrr-w29-v61/recovery-mrr-w29.img`，SHA256 `8f90b669…c1eb0`）
