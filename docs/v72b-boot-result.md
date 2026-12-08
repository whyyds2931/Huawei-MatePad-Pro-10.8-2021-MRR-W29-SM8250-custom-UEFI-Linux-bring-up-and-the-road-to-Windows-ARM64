# v72b 真机启动结果（PDR / protection-domain 验证轮）

- 刷机：2026-11-16 22:05，recovery `9656e857…`、vbmeta `fa71290a…`，DTB `8abdbd8f…`（v71-pd）
- 抓取：22:05:54 COM27 枚举，22:06 落盘 `/tmp/v72b.log`（52 164 字节），
  由 `scripts/serial-pull-b64.ps1` 分块取回，sha256 `bdf13a6a…7953c` 双向一致
- 观察窗口：启动 0 → 33.4 s 全量 dmesg；6 分 17 秒时补查 sysfs 实时状态
- 结论：**PDR 链路打通，audio_pd 报 UP；H4 被推翻；新的阻塞点是 machine driver 缺失**

---

## 1. 五环逐环（全部命中）

| 环 | 证据 | 时间 |
|---|---|---|
| 1 handle 分配 | `PDR: v72b handle allocated, locator lookup queued` | 1.109332 |
| 2 lookup 登记 | `PDR: v72b lookup added service='avs/audio' path='msm/adsp/audio_pd'` | 1.109377 |
| 3 locator 定位 | `PDR: v72b locator announced node=1 port=16385` | 1.109380 |
| 4 **PD 状态通知** | **`PDR: Indication received from msm/adsp/audio_pd, state: 0x1fffffff, trans-id: 1`** | **1.127754** |
| 5 APR 注册 | `Adding APR/GPR dev: aprsvc:service:4:3 / 4:4 / 4:7 / 4:8` | 1.128255–1.162345 |

第 4 环是唯一直接的 PD 状态证据：`0x1fffffff` = **UP**（`0x0fffffff` 才是 DOWN）。
第 3 环"静默即成功"——没有 `service lookup … failed`。

**顺序值得记下**：UP 在 1.127754，APR 注册从 1.128255 开始，晚 0.5 ms。
说明 `of_register_apr_devices(dev, svc_path)` 确实是**被 indication 唤起的**，不是启动时默认路径。

### 1.1 上一轮判据设计有误，此处更正

v72b 预检文档把"1.1 s 处 `Adding APR/GPR dev` 是否消失"当作 DTB 生效的硬信号。
实测该行**仍然出现在 1.1 s**，但 DTB 确实生效了——因为 **PD UP 本身就在 1.127 s 到达**，
两者本来就挤在同一个窗口。正确判据是二者的**相对顺序**（UP 先、注册后），
不是"注册是否推迟到更晚"。以后不要再把绝对时间戳当判据。

---

## 2. APR / q6afe 绑定：全部正确

`aprbus` 上四个服务齐全，驱动绑定无误：

| 服务 | 绑定驱动 | 说明 |
|---|---|---|
| `aprsvc:service:4:3` | `qcom-q6core` | CORE |
| `aprsvc:service:4:4` | **`qcom-q6afe`** | **AFE**（`APR_SVC_AFE = 0x4`，不是 3） |
| `aprsvc:service:4:7` | `qcom-q6asm` | ASM |
| `aprsvc:service:4:8` | `qcom-q6adm` | ADM |

platform 侧同样就绪：`q6afe-clock`、`q6afe-dai`、`q6routing` 三个驱动都已绑定对应设备。

> 一度误判为"绑定错位"（q6afe 绑到 4:4 看着像 PRM）。查 `include/dt-bindings/soc/qcom,apr.h`
> 确认 `APR_SVC_AFE = 0x4`，`4:4` 正是 AFE，绑定完全正确。教训：先查常量表再下结论。

---

## 3. H4（DSP 应用层停摆）被推翻

| 时间 | 事件 |
|---|---|
| 4.320976 | 我们发**唯一**一次 HELLO（`HELLO enqueue node=5 src=1/4294967294 len=20`） |
| 4.321103 | `HELLO xmit returned 0`，`qrtr-smd: HELLO 1/1 done, rc=0` |
| 4.321699–4.322706 | DSP **重播全部 8 条 NEW_SERVER**（port 1/2/3/7/8/10/11/13） |
| 4.322745 | DSP 再发一条 DATA（`src=5/3 → dst=1/16387`） |

DSP 收到 HELLO 后把整张服务表重播一遍——**这是活着的对端才会做的事**。
所以"1.17 s 后 DSP 整体沉默"这个描述不成立：DSP 在 4.3 s 仍在正常收发。

H4 从"不能排除"降为**不成立（至少在本轮观察窗口内）**。
v72a1b 时期的"零应答"更可能来自 DSP 名字服务对单播 HELLO / NEW_LOOKUP 的处理策略，
而不是应用层挂死。

### 3.1 副作用：4 条 `idr_alloc failed: -28`

服务重播让 APR 又走了一遍 `of_register_apr_devices`，`idr_alloc(svc_id)` 发现 ID 被占用，
返回 `-ENOSPC`（-28），于是打出：

```
4.323147 idr_alloc failed: -28   → Failed to add apr 3 svc
4.324309 idr_alloc failed: -28   → Failed to add apr 4 svc
4.325410 idr_alloc failed: -28   → Failed to add apr 7 svc
4.326473 idr_alloc failed: -28   → Failed to add apr 8 svc
```

`apr.c` 里 `apr_add_device()` 的失败路径是 `goto out`，**不会**注销已注册的设备，
所以这 4 条纯属噪声，四个服务仍在、绑定仍好。但每来一次重播就刷 4 条，
下一轮应当去重（已存在则直接跳过，不打错误）。

---

## 4. 真正的新阻塞点：machine driver 不存在

`/proc/asound/cards` 全程 `--- no soundcards ---`（6 分钟时依然）。根因不是 PD、不是 APR：

```
/sys/bus/platform/devices/sound/          → 无 driver 符号链接
cat .../sound/compatible                  → huawei,mrr-kona-snd
ls /sys/bus/platform/drivers | grep snd   → 只有 snd-sm8250（qcom,sm8250-sndcard）
```

**DTS 的 sound 节点用的是厂商私有 compatible `huawei,mrr-kona-snd`，而当前内核树里
没有任何驱动匹配它。** `snd-sm8250` 只认 `qcom,sm8250-sndcard`，不会去绑它。

这同时解释了为什么本轮 **一条 vote 都没有**：

- `q6afe_vote_lpass_core_hw()` 唯一的调用点是 `q6afe-clocks.c` 的 `.lpass_vote_clk`；
- 该时钟只有在 machine driver 建立 dai-link、真正 request/enable 时才会被点开；
- 没有声卡 → 没人 request → 没有 vote（`clk_summary` 里也确实查不到 `lpass_audio_hw_vote`）。

**所以"vote 0 次"不是"vote 成功了"，而是"vote 根本没被触发"。** v70 那 20 次
`AFE failed to vote (3)` 是当时 machine driver 还在（或某条路径在点时钟）、而 PD 未 UP 导致失败。
两者不可直接对比。

### 4.1 codec 侧现状

| 设备 | 驱动 | 状态 |
|---|---|---|
| `3370000.codec` | **`va_macro`** | 已绑定，已使能 `LPASS_HW_DCODEC`/`LPASS_HW_MACRO`/`TX_CORE_MCLK` |

`3370000.codec` 是 LPASS 的 **VA macro**（录音/语音通路），不是 WCD938x。
WCD938x 要走 SoundWire，而两条 SoundWire 仍在 deferred：

```
3210000.soundwire : supplier 3200000.rxmacro not ready
3230000.soundwire : supplier 3220000.txmacro not ready
3200000.rxmacro   : wait for supplier /soc@0/pinctrl@33c0000/rx-swr-active-state
3220000.txmacro   : wait for supplier /soc@0/pinctrl@33c0000/tx-swr-active-state
```

另有 3 个 `geni_i2c`（884000/888000/a8c000）卡在 `Failed to get 'qup-core' ICC path`。

---

## 5. 本轮定性

| 命题 | 上轮强度 | 本轮结论 |
|---|---|---|
| H3a：AP 缺 PD 属性 → 不注册 PDR listener | 强 | **证实，且已修复**（4× PD 生效） |
| H3b：ADSP 的 audio_pd 因此没 UP | 待验 | **推翻**：UP 在 1.127754 就报了 |
| H4：DSP 应用层停摆 | 不能排除 | **不成立**：DSP 在 4.32 s 响应 HELLO 并重播服务表 |
| 新：machine driver 缺失 | — | **成立，且是当前唯一挡在声卡前面的东西** |

一句话：**PD → APR → q6afe 这一整条 IPC 链本轮全部打通**，音频第一次真正卡在
"上层没有 machine driver 把 DAI 连起来 + WCD938x 的 SoundWire 还没起来"。

---

## 6. 下一轮的两个方向

**方向 A：补 machine driver（决定性问题）**

DTS 已经写好了 `huawei,mrr-kona-snd`，但没有对应驱动。两条路：

1. 写一个最小 machine driver，compatible 用 `huawei,mrr-kona-snd`，
   dai-link 先只连 `q6asm-dai` ↔ WCD938x（或先只连 VA macro 验证通路）；
2. 或者把 DTS 的 compatible 改成 `qcom,sm8250-sndcard` 复用 `snd-sm8250`——
   但需要 DT 结构与上游 dai-link 名严格对齐，改动面更大、更容易踩坑。

倾向前者：不动 DTB，只加一个驱动，风险可控。

**方向 B：先把 SoundWire 的 pinctrl 依赖解开**

`rx-swr-active-state` / `tx-swr-active-state` 在 `/soc@0/pinctrl@33c0000` 下缺失或未就绪，
导致 rxmacro/txmacro → soundwire 整条链 deferred。这是 WCD938x 出现的前置条件。
可以独立于 A 并行推进。

**不要混做**：machine driver 与 SoundWire pinctrl 分两轮，否则无法归因。

---

## 7. 采到的原始数据

```
RX 共 56 条：type=1(DATA) 7、type=2(HELLO) 1、type=4(NEW_SERVER) 16（首播 8 + 重播 8）
xmit 共 9 条：len=52 ×3、len=56 ×2、len=64 ×3、len=88 ×1
```

`len=88` 那次（1.105363）对应 avs/audio 查询响应 55 字节 + align4 + 32 字节 glink 头，
与 v72a1b 时期的推算一致。

日志原文：`logs/v72b-dmesg.log`（52 164 字节，sha256 `bdf13a6a…`）
