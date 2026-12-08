# v73a 真机结果：LPASS LPI pinctrl 内建 → SoundWire 全链路打通

日期：2026-11-16 22:45
版本：`7.2.0-g9814fb2a88ea-dirty`（补丁未提交，commit 号与前几版相同，靠配置与日志区分）
产物：`out/dualboot-mrr-w29-v73a/`（recovery `dec81d35…b119f`，vbmeta `fa71290a…40d58` 未变）
日志：`logs/v73a-dmesg.log`（50,527 字节，654 行，sha256 与设备端一致）

**一句话：只把两个 `=m` 改成 `=y`，SoundWire 就从"永远 deferred"变成"整条通了 + WCD938x 已绑定"。**

---

## 1. 唯一变量与产物

| 项 | v72b | v73a |
|---|---|---|
| `CONFIG_PINCTRL_LPASS_LPI` | `m` | **`y`** |
| `CONFIG_PINCTRL_SM8250_LPASS_LPI` | `m` | **`y`** |
| 其余全部 | — | 与 v72b 逐字节相同 |

产物核对：

```
recovery      dec81d3570eb2c13a011cb2a431a848d17f0e0ac37c75459bb143292900b119f
recovery_vbmeta fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58  (与前四版相同)
kernel gz     141a9de7dc787171ce69ed2dc8b60989218db317e79d0de04bed798498e2f0d0
dtb           8abdbd8fad52367f4d6ebd99f22edb40cd50e37203cd404154154934d6784906  (v71-pd，未改)
ramdisk       f3f0346b3c50879463405d0b7f1f961c43f0c14a48804cf8d6f1ac8e89488afa  (stable-v1，未改)
```

构建期两道断言都过：`System.map` 里 `T lpi_pinctrl_probe`、`d sm8250_lpi_data`、`d sm8250_lpi_pins` 全部在内核里，
且 `drivers/pinctrl/qcom/` 下不再产生 `*lpass-lpi*.ko`。

---

## 2. 三层验收：全部通过

### L1 —— provider 绑定成功

```
/sys/bus/platform/devices/33c0000.pinctrl/driver
  -> .../drivers/qcom-sm8250-lpass-lpi-pinctrl
```

且 `devices_deferred` 里**已经没有任何 pinctrl/soundwire 条目**，只剩三条与音频无关的
`geni_i2c … Failed to get 'qup-core' ICC path`（这是 QUP ICC 的老问题，与 v73a 无关，也没变多）。

### L2 —— 两条 SoundWire 控制器与两个 macro 都 probe 完成

```
3210000.soundwire -> qcom-soundwire
3230000.soundwire -> qcom-soundwire
3200000.rxmacro   -> rx_macro
3220000.txmacro   -> tx_macro
```

### L3 —— WCD938x 真的枚举出来了（原本只当加分项）

```
/    1.079025  qcom-soundwire 3210000.soundwire: din-ports (0) mismatch …
/    1.082058  qcom-soundwire 3230000.soundwire: din-ports (5) mismatch …
/    1.082914  wcd938x_codec audio-codec: bound sdw:2:0:0217:010d:00:4 (ops wcd_sdw_component_ops)
/    1.082931  wcd938x_codec audio-codec: bound sdw:3:0:0217:010d:00:3 (ops wcd_sdw_component_ops)
```

`0217:010d` = Qualcomm VID / WCD9380 PID，两条都绑上了。`/sys/bus/soundwire/devices` 里能看到
`sdw-master-2-0 sdw:2:0:0217:010d:00:4` 与 `sdw-master-3-0 sdw:3:0:0217:010d:00:3`。

### 附加：pinctrl state 确实被应用了（不是只 register 了 controller）

`/sys/kernel/debug/pinctrl/33c0000.pinctrl/pinmux-pins`：

```
pin 0 (gpio0): 3220000.txmacro  function swr_tx_clk   group gpio0
pin 1 (gpio1): 3220000.txmacro  function swr_tx_data  group gpio1
pin 2 (gpio2): 3220000.txmacro  function swr_tx_data  group gpio2
pin 3 (gpio3): 3200000.rxmacro  function swr_rx_clk   group gpio3
pin 4 (gpio4): 3200000.rxmacro  function swr_rx_data  group gpio4
pin 5 (gpio5): 3200000.rxmacro  function swr_rx_data  group gpio5
```

六个引脚被两个 macro 认领且功能名正确——这比"驱动绑定"强得多，是 state 解析 + mux 写入都成功的直接证据。

---

## 3. 审计预言的耦合：AFE Vote 确实被触发，而且**成功了**

审计 §2.3 指出 LPI pinctrl 的 `core`/`audio` 时钟就是 q6afe-clocks 的
102/103（`LPASS_HW_MACRO_VOTE` / `LPASS_HW_DCODEC_VOTE`），任何 mux 写入都会走
`pm_runtime_resume → clk_prepare_enable → q6afe_vote_lpass_core_hw()`；txmacro 自己也会
`clk_prepare_enable(tx->macro/dcodec)`。

实测结果：

```
/sys/kernel/debug/clk/clk_summary
 LPASS_HW_DCODEC      4  4  …  Y   3220000.txmacro  dcodec
                                  3200000.rxmacro  dcodec
                                  3370000.codec    dcodec
 LPASS_HW_MACRO       4  4  …  Y   3220000.txmacro  macro
                                  3200000.rxmacro  macro
                                  3370000.codec    macro
```

- prepare/enable 计数都是 **4**，说明 `clk_prepare_enable()` 全部成功；
- 全日志 **没有一行** `AFE failed to vote`、`DSP returned error`、`packet not transmitted`；
- `q6afe` 在整份 dmesg 里 0 条——vote 路径只在失败时打印，成功是静默的。

**结论：一旦 `audio_pd` 处于 UP，`q6afe_vote_lpass_core_hw()` 是成功的。**

这条补上了 v70 留下的悬案：v70 每 3.328 s 失败一次的 vote，不是 0015 的解析没修好，
而是当时**没有 PD UP**，AFE 侧根本没准备好应答。v72b 把 PD 打通但没人请求时钟，
所以 vote 一次都没发生；v73a 第一次真正请求，结果通过。三个版本连起来才构成完整因果。

---

## 4. 本轮仍然没有声卡，且原因和上一轮判断一致

```
/proc/asound/cards   ->  --- no soundcards ---
```

`mrr-kona.c` 还没恢复，`sound` 节点的 `compatible = "huawei,mrr-kona-snd"` 依旧无人匹配。
dmesg 里没有任何 ASoC card 注册记录，也没有 `snd_soc_*` 报错——**不是注册失败，是压根没人去注册**。
这正是 v73b 要补的那一块。

---

## 5. 需要记账的三条日志噪声（都不影响结论）

| 日志 | 含义 | 处理 |
|---|---|---|
| `din-ports (0) mismatch with controller (1)` / `dout-ports (5) mismatch with controller (6)`（3210000，3230000 对称） | 驱动读到硬件参数后，用 DT 的 `qcom,din-ports/dout-ports` **覆盖**它，覆盖前 `dev_err` 报了一句。DT 值（RX 0/5、TX 5/0）是厂商意图，硬件报的是 1/6 与 6/1（差 1，典型的 0-based/1-based 差异） | 不用改。等 v74 做播放链路时留意端口索引是否要按 DT 值算 |
| `rx_macro: Driver needs fixing: Unsorted reg_defaults, sorting the copy` | regmap 对未排序 default 表的通用提示 | 忽略 |
| `4.066 idr_alloc failed: -28` ×4 + `Failed to add apr 3/4/7/8 svc` | 4.32 s 那发 QRTR HELLO 让 DSP 重播服务表，APR 二次注册同名服务失败（ENOSPC）。设备早已存在，不影响功能 | v73b 建议把 `QRTR_DIAG_HELLO_SHOTS` 降到 **0**：H1/H4 都已排除，HELLO 已无观测价值，留着只产生这段噪声 |

---

## 6. 本轮确认的因果链（跨四个版本才闭合）

```
v71  DTB 加 4× qcom,protection-domain
      → v72b 实测：PDR 五环全通，audio_pd state=0x1fffffff (UP)，APR 4:3/4:4/4:7/4:8 注册
      → 但 SoundWire 仍 deferred（与 PD 无关的另一条链）
v73a  CONFIG_PINCTRL_(SM8250_)LPASS_LPI = y
      → 33c0000.pinctrl 绑定 → rx/tx swr-active-state 解析 → mux 写入
      → 3210000/3230000 probe → WCD938x 枚举并绑定
      → 同一过程中 AFE vote 被触发并成功（PD UP 是前提）
剩余  machine driver（v73b）→ 声卡注册
再剩  播放 BE 与 AW88262（v74）
```

---

## 7. 下一步（v73b）

唯一改动：恢复 `sound/soc/qcom/mrr-kona.c`（v57/v59/v69 三版完全相同，319 行）+ Kconfig/Makefile 条目 + `=y`。
顺带把 `QRTR_DIAG_HELLO_SHOTS` 降为 0（去噪，不改控制流）。
预期新增证据：`/proc/asound/cards` 出现卡、`debugfs/asoc` 里有
`MultiMedia1/2/3`（FE）与 `WCD Capture`（BE）四条 link。
仍不预期出声——DTB 里没有 playback BE，扬声器属于 v74。

回滚始终是 `out/dualboot-mrr-w29-v61/`。
