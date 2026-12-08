# v74-D：E3-A3 证据备份与校验（重启前置）

时间：2026-11-17 01:08–01:10
目的：在重启（会清空 `/tmp`、清空 dmesg）之前，把 v74-C/E1.5 至 v74-D/E3-A3 的全部设备侧原始证据完整取回 PC 并逐份校验。
本轮**未改内核、未改 DTS、未刷机、未动任何寄存器**；设备侧只做了 `tar` / `base64` / `dmesg` 输出。

---

## 1. 拉取脚本失效的根因（已修复）

`serial-pull-b64.ps1` 此前连续三次返回 0/900，`-Size` 传 gzip 字节数或 base64 字符数都无效。

**根因**：该脚本打开 `SerialPort` 后**没有置位 `DtrEnable` / `RtsEnable`**，而 `serial-run.ps1`（一直正常工作的那个）在 `$sp.Open()` 之前把两者都设为 `$true`。

USB CDC ACM 的设备侧（gadget）在 DTR 未置位时的行为是"不认为主机已打开线路"：命令能进，但回显与输出不回来。于是 `Wait-Prompt` 等不到 `MRR-W29#`，`Read-Until` 等不到 `$end` 标记，payload 恒为空 → 每个 chunk 都短读 → 三次重试后抛错。

**修复**（只加 4 行，不改协议）：

```powershell
$sp.DtrEnable = $true
$sp.RtsEnable = $true
$sp.Encoding  = [System.Text.Encoding]::ASCII
```

**验证**：先用 `-Size 180` 做最小闭环，返回

```
transfer sha256: 18d7cd791eab6379393007d501dedbf45b61843b11788d156db0fc8b091bce4e
saved 0 bytes ...
```

传输段成功（180 字符全部取回），`saved 0 bytes` 是因为 180 字符的 base64 被截断、gzip 解码自然得 0 字节——**属预期**，证明链路已通。

> 遗留的可用性瑕疵（未改，避免扩大变量）：脚本把**解压后**的内容写进 `-Output`，所以 `-Output *.tgz` 得到的其实是未压缩 tar。本轮按实际内容改名，未动脚本逻辑。

---

## 2. 取回的两批数据

### 2.1 `logs/v74d-e3a3-evidence.tar`（E3-A3 原始快照，设备 `/tmp/mrr-ev.tgz`）

| 项 | 值 |
|---|---|
| 设备侧 tar.gz | 11,546 B，sha256 `5e93acf41ae1b243887e7005bf70449137b2942cca29380bc85e7fc6459b3416` |
| 设备侧 base64 | 15,396 字符，sha256 `fda90f96f01d98e77f3466220f56d0403acd304fd9e05059539fc15f0fd03aae` |
| PC 侧 base64 | 15,396 字符，sha256 **完全相同** `fda90f96…`（逐字节一致） |
| PC 侧解压后 tar | 276,480 B，sha256 `e940cb5221566679787da7164137efb30cbbf8f1da3808f43e8b11415cb8cb23` |
| 条目数 | 17（13 份 dump + log + 脚本 + E2 dump + 目录项） |

解包目录 `logs/v74d-e3a3-ev/`：

| 文件 | 字节 | 说明 |
|---|---|---|
| `e3a3/r0.txt` … `r12.txt` | 各 18,399 | **13 份**全寄存器 dump，1489 行/份 |
| `e3a3.log` | 5,003 | v2 十二轮控制台 transcript（含每轮 resume_ms / lat_ms / dump_span / IRQ / 7 个关键寄存器 / S5 状态） |
| `e3a3.sh` | 3,244 | md5 `21118c22b014a913804515895970fa4b`，与推送时一致（证明设备端脚本未被篡改） |
| `e2-regs.txt` | 18,375 | E2 健康态 dump，作为差分基线 |

逐份 sha256：

```
f85aab4d…  r0.txt      9b154730…  r1.txt      67b65f52…  r2.txt
10543f2d…  r3.txt      41f5d2ba…  r4.txt      1c78c069…  r5.txt
fa437a9f…  r6.txt      4271f31d…  r7.txt      7683c9fb…  r8.txt
2db12377…  r9.txt      28d78fa3…  r10.txt     cd414b03…  r11.txt
7f726b8d…  r12.txt     ba5402ab…  e3a3.log    8c59777c…  e3a3.sh
67c97bde…  e2-regs.txt
```

（完整 64 位值见 `logs/v74d-manifest.txt`。）

### 2.2 `logs/v74d-device-state.tar`（重启前最后一份现场，设备 `/tmp/mrr-ev2.tgz`）

| 项 | 值 |
|---|---|
| 设备侧 base64 | 22,564 字符，sha256 `8ebc658f6d5c737640cefb2e5b246651fa6387a9b8996f0c25186a71fcdd5471` |
| PC 侧 base64 | sha256 **完全相同** |
| PC 侧 tar | 97,792 B，sha256 `4b76d9e93d9ed9f737355cda53d6f9b409731b3944a3b2d9f22f26e5fbe47a46` |

内容（`logs/v74d-device-state/v74d-ev/`）：

| 文件 | 字节 | 内容 |
|---|---|---|
| `dmesg-v74d.log` | 76,308 | **1,016 行完整 dmesg**，sha256 `43d6114f…` |
| `interrupts.txt` | 10,931 | `/proc/interrupts` 全表（含 IRQ 164/165 的 Edge 标注） |
| `uptime.txt` | 17 | `7360.37 58429.19` |
| `cmdline.txt` | 201 | 内核命令行 |
| `tx-control.txt` / `tx-runtime_status.txt` / `tx-autosuspend_delay_ms.txt` | 5/10/5 | `auto` / `suspended` / `3000` |
| `rx-control.txt` / `rx-runtime_status.txt` | 5/10 | `auto` / `suspended` |

dmesg 内计数自校验：`write overflow` = **23**、`link failed to connect` = **30**，与重启前控制台读数一致。

---

## 3. 备份完整性判据（逐项已过）

| 判据 | 结果 |
|---|---|
| 快照份数 = 13（r0…r12） | ✅ 13 |
| 每份大小 = 18,399 B | ✅ 13/13 |
| 每份行数 = 1,489 | ✅ 抽样与 E2 基线一致 |
| 脚本 md5 与推送值一致 | ✅ `21118c22…` |
| 设备侧 / PC 侧 base64 sha256 相同 | ✅ 两批均相同 |
| gzip 解码 CRC 通过 | ✅ 无异常抛出（.NET GZipStream 解到流尾会校验 CRC32） |
| dmesg 计数与实时读数一致 | ✅ 23 / 30 |

**结论：重启不会丢失任何 v74 期间的设备侧证据。** 原始 base64 也一并保留（`*.tar.b64`），避免二次传输。

---

## 4. 校验过程中发现的两处账目异常（如实记录，不解释机制）

### 4.1 `r0→r1`：一次 suspend 的净增为 0

`r0` 与 `r1` 的 `0x30C` 占用数**都是 13**：

```
r0  0x30C = 0x1e000d0f   [12:8] = 13
r1  0x30C = 0x10000d0f   [12:8] = 13
```

两份 dump 的差异只有 4 个地址（同一状态块别名）：自由计数 `[20:16]` 从 `0x1e` 前进到 `0x10`（回绕，即**恰好一格**）。而在 `r1→r2` 这一格中同样的事件序列产生了 `+1`（13→14）。

即：**两格事件序列相同，一格 +1，一格 +0。**

按源码，`swrm_runtime_suspend()` → `sdw_bus_clk_stop()` 的广播是**无条件**执行的（`clock_stop_not_supported` 在 probe 即固定为 `false`，`qcom.c:1774`），写成功后 `count` 应 `+1`。所以这一格要么"广播没写进去"，要么"写进去又被消费了 1 条"，两者本数据均无法区分。

影响边界：

- **不改变** `0x30C` 的 13→14→15→16 主序列与 8/8 溢出时间戳对应关系；
- **削弱**"每次 suspend 恰好 +1"这一表述——它是高概率而非严格成立；
- **支持**把结论写成"命令 FIFO 未发生**有效净排空**"，而非"每轮必 +1 且从不消费"。

`r0` 来自第一版脚本（无 `/dev/kmsg` 锚点：dmesg 中 `E3A3 D` 只有 24 条 = v2 的 12 轮 × 2，可反证），其 `e3a3.log` 已被 v2 的同名 `tee` 覆盖，故无法还原该格的完整时序。

### 4.2 `irqs()` 把 hwirq 列也算进去了；TX 中断的真实增量是 +2 而非 +1

`e3a3.sh` 的 `irqs()` 实现是：

```sh
awk 'index($0,"soundwire")>0 { n=$1; sub(/:$/,"",n); s=0
      for(k=2;k<=NF;k++) if ($k ~ /^[0-9]+$/) s+=$k
      printf "%s=%s ", n, s }' /proc/interrupts
```

`/proc/interrupts` 的行里除了每 CPU 计数，还有 **hwirq 列**：

```
 164:  11  0 ... GICv3  330 Edge  soundwire
 165:  55  0 ... GICv3  329 Edge  soundwire
```

`k=2..NF` 把 `330`/`329` 一并求和，于是打印出 `164=341`、`165=357`。**固定偏移，差值有效，绝对值无意义。**

用差值重算 v2 的 12 轮（`logs/v74d-e3a3-ev/e3a3.log`）：

| 轮 | 结果 | RX  Δ | TX  Δ |
|---|---|---|---|
| R1–R11 | 4 OK / 7 FAIL | 0 | **+2** |
| R12 | FAIL（dump 耗时 216.3 ms，其余轮 ~28 ms） | 0 | **+5** |

**与 E3-A 的差异**：E3-A 的 `S1` 在 `echo on` 返回后**立即**采样，12/12 都是 `dIRQ_T = +1`。两者唯一的方法差异是 **E3-A3 把采样点放在全寄存器 dump 之后**。⇒ 多出来的那 1 个（R12 长 dump 多出 4 个）**归属于"在 active 窗口内停留"，不归属于 resume**。

**自洽性校验**：`341-330=11`（RX）、`384-329=55`（TX），与重启前 `interrupts.txt` 的 `11`/`55` 完全吻合。数据本身没错，错的只是绝对值读法。

影响边界：

- **不改变**"中断数与起帧成败无关"（12 轮 TX 增量恒定 +2，OK/FAIL 无差别）；
- **不改变**"RX master 12 轮零唤醒"（Δ 恒 0）；
- **改变**"每次 resume 恰好 +1 个 TX 中断"的引用方式——该数字来自 E3-A 的即时采样，引用 E3-A3 的数据时必须扣掉 dump 窗口偏移；
- **新增一条观测**：active 窗口停留越久，TX 中断越多（28 ms → +1，216 ms → +4）。

### 4.3 机制已找到：**寄存器 dump 本身会产生中断**（dump 不是无副作用的）

dmesg 里有一类此前未被使用的消息，共 **19 条**：

```
qcom_swrm_irq_handler: SWR read FIFO underflow fifo status 0x%x
```

源码（`qcom.c:776-782`）显示：该消息来自中断处理的 `SWRM_INTERRUPT_STATUS_RD_FIFO_UNDERFLOW`（BIT 5）分支，打印的 `value` 是**现场 `reg_read(SWRM_REG_CMD_FIFO_STATUS)` 的值，即 `0x30C` 本身**。

**时间戳与每轮 dump 窗口完全重合**：

| dmesg 时刻 | 打印的 FIFO 状态 | 对应 dump | dump 里 `0x30C` |
|---|---|---|---|
| 6107.246833 | `0x1c000c0f` | 我的 `wc -c` 探测 | — (count 12) |
| 6114.041581 | `0x1e000d0f` | **`r0`**（v1 那一轮） | `0x1e000d0f` ✅ |
| 6198.649971 | `0x10000d0f` | **`r1`** | `0x10000d0f` ✅ |
| 6202.030465 | `0x12000e0f` | **`r2`** | `0x12000e0f` ✅ |
| 6239.509 / .558 / .610 / .664 | `0x1600100f` ×4 | **`r12`**（dump 耗时 216 ms） | `0x1600100f` ✅ |

**结论**：

1. 每次 dump **必然产生 1 个中断**，R12 的慢 dump 产生 4 个。这正是 §4.2 里"+2 而非 +1"与"R12 +5"的来源——**可完整解释，无需引入新假设**。
2. dump 遍历 `0x0..0x1740` 时会读到**FIFO 数据端口一类的地址**，读动作本身触发了一次 RD FIFO 访问 → 空 → underflow 中断。也就是说 **debugfs 全量 dump 不是被动观测**：它在每次采样时都会给控制器打一个中断。
3. 好消息：该中断走的是 BIT(5) 分支，只做一次状态读 + 一次日志，**不写 FIFO、不触发 FLUSH**（FLUSH 在 BIT(6)/BIT(7)），所以不会改变 WR FIFO 的占用数——上表的 count 与 dump 读数逐位一致即为证明。
4. **额外的免费数据**：dmesg 里留下了 19 个**独立时刻**的 `0x30C` 读数，可作为逐轮 dump 之外的第二条时间序列（6107→12、6114→13、6198→13、6202→14、6206→15、6210→16 …）。

**对下一步的直接影响**：重启后的"首次只读快照"必须考虑两点——dump 会**自己触发 resume**，也会**自己在 dmesg 里留下一条 underflow**。因此采样协议应显式记录：采样前的 `runtime_status`、采样窗口内新增的 dmesg 行、采样后的 `runtime_status`，否则"resume 是否成功"会被 dump 自身的行为污染。

具体地址（哪些偏移触发读访问）本轮**未定位**，不做推断。

---

## 5. 下一步（需在重启后执行）

按约定顺序：**重启 → 首次只读快照 → 三态判别**。

重启前必须遵守：

1. 不做任何 `echo on`、手动 FLUSH、`MCP_BUS_CTRL` 写入；
2. 重启后**先**确认 `power/control` 是否为 `auto`、`runtime_status` 是否为 `suspended`——若设备在 probe 后自动进入 autosuspend，则第一次 dump 仍会触发 resume，必须像 E3-A3 一样把采样放在 `echo on` 返回后的 active 窗口内；
3. 只读 `0x30C` / `0x014` / `0x004` / `0x100` / `0x370`，外加 TX Master 与 TX Macro 的 `runtime_status`。

三态判别的含义（按本轮讨论修正后的版本）：

| 首次快照 | 能说明 | 不能说明 |
|---|---|---|
| `count=0` 且 `0x014=0x01` | FIFO 干净、状态位为 1 | 总线实际传输正常 |
| `count=0` 且 `0x014=0x08` | FIFO 干净但状态位非 1 | 不能直接证明启动脉冲被吞（重启后首态与反复 resume 态不等价） |
| `count≠0` | 存在非空 FIFO | 不能直接归因于固件残留 |
