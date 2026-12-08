# v74f / T-1 验收结果：这一干预否证，音频修复路线暂停

日期 2026-11-17 · 一次性实验，按预登记协议执行并停止

> 范围声明：本文否证的是"**在 `clk_prepare_enable(hclk)` 后加 1 ms 延时**"这一个具体干预，
> 不是"所有时序因素"。详见下文「这次结果说明了什么」。

## 预登记的成功/失败标准（实验前已固定）

| 项 | 约定 |
|---|---|
| 修改 | 仅 `swrm_runtime_resume()` 内 `clk_prepare_enable(hclk)` 之后加 `usleep_range(1000, 1100)` |
| 测试 | 最多 8 次真实 suspend→resume |
| 成功 | 8 次均通过起帧检查，`link failed` 增量恒 0 |
| 失败 | 任意一次出现起帧失败即停止 |

## 结果

```
=== T1 START n=8 ctl=auto delay=3000 lf=0 ov=0 up=625.53
C1 ok   st=active lf=0 up=625.56
C2 FAIL dLF=1    st=active up=629.28
=== T1 END STOP lf=1 ov=0 up=629.29
```

```
[  629.268138] qcom-soundwire 3230000.soundwire: swrm_wait_for_frame_gen_enabled: link status not disconnected
[  629.268783] qcom-soundwire 3230000.soundwire: link failed to connect
```

**判定：FAIL。T-1 这个干预被否证。** 第 1 轮通过，3.72 s 后第 2 轮失败。

## 镜像身份（排除"刷错镜像"这一解释）

| 来源 | 版本串 |
|---|---|
| 设备 `/proc/version` | `#36 SMP PREEMPT Tue Nov 17 01:57:35 CST 2026` |
| `out/candidate-v74f-hclk-settle/Image-mrr-w29` | `#36 SMP PREEMPT Tue Nov 17 01:57:35 CST 2026` |
| `out/candidate-v73b-mrr-kona/Image-mrr-w29` | `#35 SMP PREEMPT Mon Nov 16 23:00:16 CST 2026` |

三者对照，运行的确实是带 1 ms 延时的 v74f。

## 这次结果说明了什么

**1. 被否证的只是这一个具体干预，不是"所有时序因素"。**
1 ms 加在 `clk_prepare_enable(hclk)` 与 `CLK_START` 脉冲之间，是"时钟刚使能、未稳定就发脉冲"
这一假设的最直接测试。加进去之后失败照旧，签名与随机性都与加之前一模一样
（同一次启动、相隔 3.72 s、先成后败），说明**这个量级、这个插入点的等待不起作用**。
它不能推出"时序无关"：更长的延时（10–100 ms）、不同的插入点（脉冲之后、`clk_prepare` 与
`clk_enable` 之间）都没有被这个实验覆盖。

**2. 与 A2 并列后的准确边界。**
A2 排除的是**驻留时长**（5 s 与 300 s 完全对称）；本轮排除的是**脉冲前 1 ms**。
两条各管一段，合起来仍然只是"这两个具体的时间量无关"，不足以升级成"故障与时序无关"。
把它们当作"指向状态性原因"的**弱证据**可以，当作结论不行。

**3. 剩下的结构性差异仍是假设，不是结论。**
分支 B 与 init 的唯一"动作相同、前置状态不同"之处，是 init 在 `COMP_CFG.ENABLE=0` 时发
`CLK_START` 脉冲，而分支 B 在 `ENABLE=1` 之后发。这是一个**待验证的假设**：
目前没有任何证据证明它就是根因。也不建议用"直接改写 `COMP_CFG` 再观察"的方式验证——
那会把实验从"加一个睡眠"升级成"直接操作硬件寄存器状态"，风险等级完全不同。

## 仍然未获解释的观察（保持原样，不合并成结论）

- 失败时 `0x014` 读到 `0x08`（bit3），而 bit0 是帧发生器。`0x014` 没有符号定义，
  不能仅凭 bit3 推断硬件内部状态。
- 失败时 FIFO 计数有时接近满、有时几乎全空；冷启动第一次 resume 在近乎全空时也失败。
  FIFO 满不是必要条件这一条不变。

## 按约定收尾

- 源码已回滚：`git apply -R 0018-...patch`，`qcom.c` md5 回到 `49876c1e…`，`git diff` 为空。
- 补丁与构建产物保留：`patches/diag/0018-swrm-resume-hclk-settle-v74f.patch`、
  `out/candidate-v74f-hclk-settle/`、`out/dualboot-mrr-w29-v74f/`。
- 设备当前仍运行 v74f 镜像（与 v73b 只差一个 1 ms 睡眠，功能等价）。
  要刷回 v73b 只需进 fastboot 后执行：
  `powershell -File scripts\flash-dualboot-recovery-v73b.ps1 -ConfirmFlash`
- 音频驱动移植到此暂停，不再继续消耗时间。

## 现场文件

| 文件 | 内容 |
|---|---|
| `logs/v74f-t1-result.log` | 完整现场记录（版本串、状态、日志、dmesg 片段） |
| `logs/v74f-t1-dmesg.log` | **完整 668 行 dmesg**，已从设备拉回并校验 sha256 `e855b4be…abcf47`（51586 B，与设备端逐字节相同） |
| `logs/v74f-t1-dmesg.log.b64` | 同一内容的原始 base64 备份（避免再次传输） |
| `docs/v74f-preflash-audit.md` | 刷机前审计 |
