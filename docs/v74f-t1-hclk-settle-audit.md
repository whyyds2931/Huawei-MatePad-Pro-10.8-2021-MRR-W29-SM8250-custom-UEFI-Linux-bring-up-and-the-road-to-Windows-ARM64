# v74-F / T-1 补丁审计：resume 中 hclk 稳定等待 1 ms

- 日期：2026-11-17 01:50 – 02:00
- 范围：`drivers/soundwire/qcom.c`，**一个 hunk，+10 / -0**
- 构建树：WSL `~/matepad-linux-kernel`（HEAD `9814fb2a8`，分支 `v70-q6afe-vote`）
- 基线：v73b（设备当前在跑），config **零漂移**（`kernel.config.diff` 为 0 字节）
- 产物：`out/candidate-v74f-hclk-settle/`
- 状态：**已编译、已打包，未刷机**

---

## 0. 一句话

补丁只做一件事：在 `clk_prepare_enable(ctrl->hclk)` 返回之后、`clock_stop_not_supported` 分支判断之前插入 `usleep_range(1000, 1100)`。反汇编证明它落在 `clk_prepare` → `clk_enable` **都完成之后**，且两条分支共用。除此之外没有任何改动。

---

## 1. 补丁全文（21 行，sha256 `f63ec4ea…`）

```diff
diff --git a/drivers/soundwire/qcom.c b/drivers/soundwire/qcom.c
index 3d8f5a81e..98481c1b3 100644
--- a/drivers/soundwire/qcom.c
+++ b/drivers/soundwire/qcom.c
@@ -1713,6 +1713,16 @@ static int __maybe_unused swrm_runtime_resume(struct device *dev)
 
 	clk_prepare_enable(ctrl->hclk);
 
+	/*
+	 * DIAG(v74f/T-1): let the interface clock settle before the
+	 * self-clearing CLK_START pulse.  Suspend gates hclk on every cycle
+	 * (clk_disable_unprepare() below), so resume issues the pulse on a
+	 * domain that was just un-gated.  Without settling, the pulse is
+	 * silently dropped on some resumes and the frame generator never
+	 * starts, even though every register still holds its value.
+	 */
+	usleep_range(1000, 1100);
+
 	if (ctrl->clock_stop_not_supported) {
 		reinit_completion(&ctrl->enumeration);
 		ctrl->reg_write(ctrl, SWRM_COMP_SW_RESET, 0x01);
```

文件：`patches/diag/0018-swrm-resume-hclk-settle-v74f.patch`（纯 LF，`git apply --check` 在干净树上通过）。

**没有**改动：DTS、IRQ 触发类型、`COMP_CFG` 写序、FIFO 深度、`MCP_BUS_CTRL` 的值、init 序列、`wr_fifo_depth`、任何错误处理。

---

## 2. 插入位置：三重独立证明

### 2.1 源码顺序断言（构建时强制）

```
==> settle hunk verified: +10/-0, clk@1714 < settle@1724 < pulse@1754
```

脚本用 `grep -n` 取三处最后一次出现的行号，要求 `clk_prepare_enable < usleep_range < SWRM_MCP_BUS_CLK_START);`。注意 `pulse` 取的是 `tail -1`，即分支 B 的 `qcom.c:1744`（应用补丁后为 1754），不是分支 A 的 1723 —— 这一点在脚本里靠"精确匹配 `CLK_START);` 结尾"保证（分支 A 的写法带 `<< SWRM_EE_CPU`，不匹配）。

### 2.2 反汇编控制流（构建后核实）

```
20d0:  bl   clk_prepare
20d4:  cbz  w0, 21d8          ; prepare OK -> enable
21d8:  bl   clk_enable
21e0:  cbz  w0, 20d8          ; enable OK  -> 20d8
...
20d8:  mov  x0, #0x3e8        ; 1000
20dc:  mov  w2, #0x2
20e0:  mov  x1, #0x44c        ; 1100
20e4:  bl   usleep_range_state
20e8:  ldrb w0, [x19, #1088]  ; ctrl->clock_stop_not_supported
20ec:  cbz  w0, 2208          ;   -> 分支 B（本板走这条）
20f0:  ...                    ;   -> 分支 A
```

**结论**：正常路径是 `clk_prepare` → `clk_enable` → `usleep_range(1000, 1100)` → 分支判断。延时**不在** prepare 与 enable 之间，**也不在**分支内部，而是两条分支的分叉点之前。

`21ec` 处还有一份同样的 `usleep_range(1000, 1100)`，那是 `clk_enable` 失败路径的副本 —— 因为源码没有检查 `clk_prepare_enable()` 的返回值，失败时同样继续往下走。这是**既有行为**，本次未改变其语义（见 §3.3）。

### 2.3 常量值

`x0 = 0x3e8 = 1000`、`x1 = 0x44c = 1100`，与 `usleep_range(1000, 1100)` 一致，单位微秒。

---

## 3. 错误路径与上下文审核

### 3.1 这个上下文能睡眠（硬证据）

同一个 `.pm` 结构体里的 `swrm_runtime_suspend()`，在 `qcom.c:1800` 已有 `usleep_range(300, 305)`。驱动内另有 8 处 `usleep_range`（`:418/:444/:466/:508/:544/:547/:561/:839/:871`）。`runtime_resume` 回调运行在 pm 工作队列的进程上下文，不是 atomic 上下文，`usleep_range` 合法。

用 `udelay(1000)` 会违反"原子上下文不可用"的风险，这里不需要，也没用。

### 3.2 resume 函数没有提前返回，延时不会跳过任何清理

`swrm_runtime_resume()` 全文只有一个 `return 0`，位于函数末尾。内部没有任何 `return ret` / `goto err`。因此插入延时**不可能**改变错误路径：没有错误路径可改变。

（分支 B 末尾的 `sdw_bus_exit_clk_stop()` 失败只 `dev_err`，仍返回 0 —— 既有设计，未动。）

### 3.3 `clk_prepare_enable()` 返回值未检查：本次不修，但要写明

原代码就忽略了返回值，补丁**没有**改变这一点。后果是：若 `clk_prepare` 或 `clk_enable` 失败，函数照样执行 1 ms 延时、照样写寄存器。这在改动前后一致，所以不构成本次实验的混淆变量。

如果将来要修，是一个独立的、与本假设无关的改动 —— **不在本轮范围内**。

### 3.4 影响面：两条分支都 +1 ms

延时放在分叉之前，因此：

| 路径 | 本板是否走 | 影响 |
|---|---|---|
| 分支 B（`clock_stop_not_supported == false`） | **是，恒走** | +1 ms |
| 分支 A（`reinit_completion` + `qcom_swrm_init`） | 否 | +1 ms（无害） |

分支 A 的 `SWRM_COMP_SW_RESET` 写同样发生在时钟刚使能之后，理论上也需要 settle，所以这里不特殊化是合理的；但它意味着"1 ms 也作用在本板不执行的代码上"。若要绝对零外溢，可把延时移到 `} else {` 之后 —— 代价是补丁要贴着版本判断插入，diff 更大且更易错。**当前选择共用位置，接受这条已知外溢。**

### 3.5 时序预算

- `autosuspend_delay_ms = 3000`，1 ms 占比 0.03 %，不会引起反复 suspend/resume 抖动；
- `swrm_wait_for_frame_gen_enabled()` 本身要轮询最多 50 ms，1 ms 相对可忽略；
- 只影响 resume 起点，不进音频数据路径，不增加播放/录音延迟。

---

## 4. 回滚

| 对象 | 方法 |
|---|---|
| 源码 | `git -C ~/matepad-linux-kernel apply -R /mnt/h/matepad-linux/patches/diag/0018-swrm-resume-hclk-settle-v74f.patch` |
| 源码（彻底） | `git -C ~/matepad-linux-kernel checkout -- drivers/soundwire/qcom.c`（该文件无其他改动，`numstat` +10/-0 已断言） |
| 镜像 | 刷回 `out/dualboot-mrr-w29-v73b/`（设备当前正在跑的那一版） |

**注意一个已经踩到的坑**：`H:\matepad-linux\linux` 是参考副本，`git config core.autocrlf = true`。在那棵树上执行 `git checkout` 会把文件变成 CRLF，`md5` 从 `49876c1e…` 变成 `1af51856…`。真正的构建树在 WSL ext4（`~/matepad-linux-kernel`），**只有那棵树需要回滚**，而且它没有这个问题。

---

## 5. 构建结果

```
==> source: 9814fb2a8 on v70-q6afe-vote
==> already applied: 0017-qrtr-pdr-v72b.patch
==> applied: 0018-swrm-resume-hclk-settle-v74f.patch
==> settle hunk verified: +10/-0, clk@1714 < settle@1724 < pulse@1754
==> config delta vs v73b:
  (none)
==> config is byte-identical to v73b
  CC      drivers/soundwire/qcom.o          <- 唯一重编的驱动对象
  ...
==> link check: mrr_kona_platform_probe built in, qcom_snd_parse_of unique
```

| 断言 | 结果 |
|---|---|
| `qcom.c` diff 精确 +10/-0、单 hunk、hunk 落在 `-1713,6 +1713,16` | ✅ |
| `usleep_range(1000, 1100);` 在 diff 中恰好出现 1 次 | ✅ |
| 源码顺序 `clk_enable < settle < pulse` | ✅（1714 < 1724 < 1754） |
| `kernel.config` 与 v73b 逐字节相同（diff 0 字节） | ✅ |
| `DRIVER_SHA` = `a9b7d02a…`（mrr-kona.c 未漂移） | ✅ |
| 只有 `qcom.o` / `smd.o` / `mrr-kona.o` 重编，其余复用 | ✅ |
| `qcom_snd_parse_of` 在 `System.map` 中唯一 | ✅ |

产物（`out/candidate-v74f-hclk-settle/`）：

```
837e0019ddf0d358c3cdc419fdaf54319ee12f5d4f978baeb16d5bfe64fa68c7  Image-mrr-w29      (55,087,616 B)
576cc8c00ac6e0c6d28e208ed8f15886a8243db77ee069eaa35e9ce6e7b4238f  Image-mrr-w29.gz   (16,665,907 B)
8abdbd8fad52367f4d6ebd99f22edb40cd50e37203cd404154154934d6784906  ...v71-pd.dtb      (133,752 B)
```

`Image` 大小与 v73b **逐字节相同**（55,087,616 B）是预期的：内核镜像按页对齐，多 10 行 C 代码不会跨页。

---

## 6. 判据（按你的定义，不加解释）

- 连续 **8 次**真实 `suspend → resume`；
- 判据：`dmesg | grep -c "link failed to connect"` **增量为 0**；
- **任意一次失败即刻停止**，回滚，不再尝试 T-2；
- 测试期间不执行 `clk_summary`、不 dump 寄存器、不读 `0x30C`。

单轮验证命令（`STATUS.txt` 里也有，纯 sysfs）：

```sh
D=/sys/devices/platform/soc@0/3230000.soundwire
cat $D/power/runtime_status                  # 期望 suspended
dmesg | grep -c "link failed to connect"     # L0
echo on > $D/power/control; sleep 0.2
cat $D/power/runtime_status                  # 期望 active
dmesg | grep -c "link failed to connect"     # L1，必须等于 L0
echo auto > $D/power/control
while [ "$(cat $D/power/runtime_status)" != suspended ]; do sleep 0.2; done
```

---

## 7. 我必须提前说清的三个风险

1. **1 ms 可能不够。** 若时钟域需要 5–10 ms，8 轮里仍会出现失败，而失败会被判为"T-1 否"，尽管方向可能是对的。这是"只赌一次"的代价，接受。
2. **原本就有 58 % 成功。** 若 8 轮全过，严格说只能证明"在 8 轮里失败率显著下降"，不能证明"机制就是时钟竞争"。要更强结论需要更多轮次或直接测量 —— 本轮不做。
3. **反向风险**：如果真实机制是 `COMP_CFG.ENABLE` 前置状态（T-2），1 ms 延时不会有任何效果，8 轮会照败。届时按约定停手，不再开 T-2。

---

## 8. 文件清单

| 路径 | 内容 |
|---|---|
| `patches/diag/0018-swrm-resume-hclk-settle-v74f.patch` | 补丁本体，纯 LF，sha256 `f63ec4ea…` |
| `scripts/build-candidate-v74f-hclk-settle.sh` | 构建脚本（含 0017 基线规范化、单变量断言、config 零漂移断言） |
| `out/candidate-v74f-hclk-settle/` | Image / Image.gz / dtb / config / `v74f-source.diff` / `STATUS.txt` / `SHA256SUMS` |
| `logs/build-v74f-hclk-settle.log` | 完整编译日志 |
