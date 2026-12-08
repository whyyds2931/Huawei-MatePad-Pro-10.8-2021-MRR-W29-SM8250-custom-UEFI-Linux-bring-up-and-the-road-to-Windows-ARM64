# v74-C / E1.5：TX master runtime PM 隔离实验（结果：C，但比判据模板多出两条隔离证据）

- 设备：MRR-W29，v73b 内核（`Image c93edb53…`），**未改内核、未改 DTS、未重建、未刷机、未改诊断工具**
- 唯一写入点：`/sys/devices/platform/soc@0/3230000.soundwire/power/control`，原值 `auto` 已被记录并由 `trap` 恢复
- 脚本：`tools/v74c/e1v5.sh`（2103 B / 83 行 / md5 `6737bffd2d3d46477718dc88b0bca79f`，设备端 md5 一致）
- 日志：`logs/v74c-e1v5.log`
- 关联：`docs/v74c-swrm-fifo-audit.md`

---

## §1 执行情况（对照修正版协议）

| 步骤 | 要求 | 实际 |
|---|---|---|
| 一 | 记录原始 `control` / `runtime_status` / `autosuspend_delay_ms` + 报错计数与时间戳 | `auto` / **`suspended`** / `3000` / 13 条，最后一条 dmesg 时间戳 `4427.107` |
| 二 | `echo on`，确认 `control=on` **且** `runtime_status=active`，否则停止 | `CONTROL=on` / `RUNTIME_STATUS=active` → 通过（另附 `!= on` / `!= active` 两条 ABORT 分支，均在脚本内） |
| 三 | 一次 `./pcmcap cap 1`，完整保留 open / HW_PARAMS / 所有 SoundWire 错误 / 时间 / runtime_status | 全部保留，见 §2 |
| 四 | 恢复**原值**（不假定 `auto`），异常退出也要恢复 | `trap restore EXIT` + `trap 'exit 130' INT TERM`，`ORIG` 变量保存。实测 `RESTORED_CONTROL=auto` |

原始 `runtime_status` 是 `suspended`（不是 active）。按你的要求先记录、不假设——这反而成了本轮最有用的一个前提：**`echo on` 会触发一次纯 resume，无流、无 capture，是 resume 路径最干净的观测点。**

---

## §2 三个关键观测

### O1（新，且独立于 FIFO）：一次**纯 resume** 的帧发生器检查失败

```
[4431.444775] 3230000.soundwire: swrm_wait_for_frame_gen_enabled: link status not disconnected
[4431.455673] 3230000.soundwire: link failed to connect
```

时刻 `4431.44`，起因是 `echo on`，**此时没有任何 PCM、没有任何流、没有任何命令**。resume 分支 B 执行后，`SWRM_COMP_STATUS.BIT(0)` 仍为 0。

⇒ **resume 自身就恢复不到"帧发生器已运行"的状态。** 这一点不再依赖开流、不再依赖 FIFO，是独立成立的观测。

（此前 swr2 的帧同步失败只在 1720/3133/3292/3411 出现过，1601–1612 那几簇没有；现在补上了最干净的一次。）

### O2：`control=on` 期间仍有 1 次 `err write overflow`

```
[4432.523902] 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
```

窗口 `4431.44 → 4432.52` 内 `control=on`，`runtime_status` 前后都是 `active`，**期间没有任何 runtime suspend，因此没有任何 `sdw_bus_clk_stop()` 广播**。这次报错只能来自 PCM 写路径。

⇒ **capture 写路径确实会撞上这个检查。** 这条把审计报告 §5.2 里"≤5/13 可能是开流写"从"可能"变成了"确定至少有一条"。

### O3：恢复 `auto` 后 +3.82s，正好再来 1 次

```
[4436.345219] 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
```

`4436.345 − 4432.523 = 3.822s`，而 `autosuspend_delay_ms = 3000`，脚本结束到真正 idle 之间还有约 0.8s。恢复后 `runtime_status` 已回到 `suspended`。

⇒ **suspend 广播路径也会撞上同一个检查。** 这次是单变量：从 `on` 改回 `auto` 这一个动作，多出且仅多出 1 条报错。

**计数账：13 → 14（PCM 写）→ 15（suspend 广播）。两个来源各 +1，互不混淆。**

### 判据映射

| 结局 | 本轮 |
|---|---|
| A：报错消失、`hw_params` 仍 -22 | ✗ |
| B：报错消失、`hw_params` 成功 | ✗ |
| **C：报错仍然出现** | **✓ 命中** |

按你的口径，C 的含义是"支持非 autosuspend 专属故障"，且**不能直接证明 FIFO 真满**，需要先取 `wr_fifo_depth` 与 `SWRM_WR_CMD_FIFO_CNT` 的真实值。

但本轮数据还能往前推一步，见 §3。

---

## §3 由观测推出的四条推论

### 推论 1：同一句日志有两个独立来源，且两者都已分别证实

不再需要靠 3~4s 的时间相关性去推断。O2 关掉了 suspend 变量仍报错，O3 只改回 `auto` 就多一条——两个方向都做了单变量隔离。

### 推论 2：这个"满"判据状态在实验开始前就已经成立

`4431.44` 到 `4432.52` 之间：

- resume 分支 B **不发任何 SoundWire 命令**（`sdw_bus_exit_clk_stop()` 对 `simple_clk_stop_capable` 的 slave 零传输，见审计 §0.2/S2）；
- 期间唯一一次写尝试（4432.52）**在写之前就被拒绝**，FIFO 没进东西。

⇒ 4432.52 那次检查读到的 `count == wr_fifo_depth`，**不可能由这个窗口内的活动造成**，只能是从更早的状态继承下来的。

### 推论 3（对假设排序的实质影响）：**"棘轮累积"模型解释不了"第一次开流就报错"**

审计 §5.1 里我给 H-3 留了一条退路："引擎早死 → 每次 suspend 塞 1 条 → 攒够 depth 条后开始报错"。

这条退路现在有算术问题：

- 第一次报错在 `1601.08`，而 `1601` 正是 v74 **首次**开 PCM 的时刻；
- 在此之前 uptime 已 1600s，但**没有任何报错**（基线显示 1601 之前共 0 条）；
- runtime suspend 只在"有一次 resume"之后才可能发生，而 resume 需要使用者。**1601 之前没有被任何流唤醒过** → 最多只有 probe 后那一次 autosuspend → 最多 1 条广播命令；
- 那么 count ≤ 1。若 `wr_fifo_depth = 8`（常见值），第一次开流的写检查应当是 `1 < 8` → **通过**，不会报错。

⇒ 要让"棘轮"成立，`wr_fifo_depth` 必须是 **≤ 1**。而 1 条深度的命令 FIFO 在这类 IP 上不合理。

**所以只剩三种可能：**
1. `wr_fifo_depth == 0`（H-4 大幅上升）；
2. `SWRM_WR_CMD_FIFO_CNT` 读回值不反映真实状态（H-6 回升）；
3. 存在我们尚未统计到的命令源，在 1601 之前就发生过写入（目前没找到，但没穷尽）。

### 推论 4：审计报告里 H-4 的"反对证据"作废

审计 §5.1 我写 H-4 的反对证据是："若 depth==0，probe 期任何一次 SDW 读都会报错，而日志里没有"。

这个前提**站不住**：

- `wcd938x_sdw_probe()` 里**没有任何 regmap 访问**（已逐行确认，只做 `of_property_read_u32_array`、属性赋值、`devm_regmap_init_sdw`、`component_add`）；
- TX 侧 regmap 在 probe 里被显式设为 **cache-only**（`regcache_cache_only(wcd->regmap, true)`），直到枚举完成，写走缓存不上总线；
- slave 的枚举信息来自 `qcom_swrm_enumerate()` 读**硬件枚举状态寄存器**，不需要任何命令传输。

⇒ **"1601 之前没有任何 SDW 传输"是一个合理假设，不是已证事实**。之前用它排除 H-4 是不成立的，现在撤回。

---

## §4 假设排序（E1.5 后）

| 排名 | 假设 | 变化 | 依据 |
|---|---|---|---|
| **H-4** | `wr_fifo_depth == 0`（COMP_PARAMS[14:10] 读出 0） | **中 → 高** | 推论 3：棘轮模型要求 depth ≤ 1；`0==0` 是"第一次写就必然失败"的唯一简单解释 |
| **H-3'** | 该判据状态长期存在、分支 B 无法自愈 | 保持中高 | 推论 2：窗口内零成功写，状态是继承的 |
| **H-1** | resume 分支 B 恢复不完整 | **高（已独立证实一半）** | O1：纯 resume 就把帧发生器留在了未启动状态 |
| **H-2'** | 报错来自 suspend 广播 | **已证实（至少 1 条）** | O3 单变量隔离 |
| H-5 | `COMP_CFG.ENABLE` resume 后为 0 | 中 | 与 O1 一致（帧发生器要 `COMP_CFG.ENABLE` 才可能起），但 swr2 偶发通过仍需解释 |
| H-6 | 计数寄存器读回不可信 | **中 → 中** | 推论 3 的第 3 种解释；仍未排除 |
| H-7 | EE 归属 | 排除 | v1.5.1 上 init/resume 都不写 `LINK_MANAGER_EE` |

**注意 H-4 与 H-1/H-5 不是互斥关系**：H-4 解释"写命令永远进不去"，H-1/H-5 解释"帧发生器起不来"。O1 已经证明帧发生器问题**独立于** FIFO 存在，所以很可能**两个缺陷同时存在**。

---

## §5 下一步：E2（需你授权，代价是 2 个寄存器）

按你上一轮的排序，E2 优先读 FIFO 深度与计数。现在可以把范围压到最小。

| 地址 | 寄存器 | 字段 | 用途 |
|---|---|---|---|
| `0x100` | `SWRM_COMP_PARAMS` | `[14:10]` | `wr_fifo_depth`。**若为 0，H-4 直接结案** |
| `0x30C` | `SWRM_CMD_FIFO_STATUS` | `[12:8]` / `[20:16]` | 当前写 FIFO / 读 FIFO 计数 |
| `0x04` | `SWRM_COMP_CFG` | `BIT(0)` | `ENABLE` 是否为 1（顺带验证 H-5，同一次读，零额外代价） |

判定表：

| depth | count | 结论 |
|---|---|---|
| 0 | 0 | **H-4 成立**：驱动从未写入过一条命令，硬件无辜；修 `wr_fifo_depth` 来源即可 |
| N>0 | N | 真满：引擎不消费，回到 H-1/H-5 |
| N>0 | <N | 与日志矛盾 → 说明读的不是同一时点，或 `count` 字段位域错 |
| 0x1F / 0xFFFFFFFF | 任意 | 寄存器不可信（H-6），回到电源域 |

**必须先说清 E2 的副作用**：`/sys/kernel/debug/qualcomm-sdw/qualcomm-registers` 的 `show` 会 `pm_runtime_get_sync()`（qcom.c:1511），**会改变现场**（一次额外 resume + 后续 autosuspend，按 O3 的经验会再多 1 条报错）。所以：

- E2 不能在 E1.5 的窗口内做，必须单独一轮；
- 读之前先 `control=on` 钉住 active，可以避免"读的动作本身引发一次 resume→suspend"污染；
- 读到的 `count` 仍然是"读的这一刻"的值，不能代表写失败那一刻，所以**只在 `depth` 上它是决定性的**。

**E2 只需要回答一个问题：`depth` 是不是 0。** 这一个数字决定后面是"改深度读取/搬运"还是"补 resume 恢复"。

---

## §6 明确没做

- 没有构建、没有刷机、没有改一行内核源码
- 没有改 DTS（`qcom,din-ports` / `qcom,dout-ports` 的 +1 差异仍原样留着）
- 没有读 `qualcomm-registers`（留到 E2）
- 没有在 `control=on` 期间做第二次 PCM 尝试（协议是"只测一次"）
- 没有把 `pcmctl` 的 mixer control 改动（当前仍为 1，维持 v74-A 结束时的状态）
