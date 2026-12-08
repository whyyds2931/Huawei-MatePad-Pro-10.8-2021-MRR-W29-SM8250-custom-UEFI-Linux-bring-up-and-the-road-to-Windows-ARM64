# v73a 构建前审计：Kconfig 依赖 × provider probe 路径 × DAI Link 完整性

日期：2026-11-16 22:40
前置：`docs/v73-preflight-audit.md`（源码考古与两轮拆分）
范围：按评审意见补齐三处——Kconfig 依赖链、provider probe 路径、mrr-kona 的 DAI Link 完整性
结论：**三条都可构建，但审计发现 v73a 无法做到"纯 pinctrl 实验"**，原因见 §2.3，必须先记账

> 实测结果见 `docs/v73a-boot-result.md`：L1/L2/L3 全过，§2.3 预言的 vote 触发也确实发生且成功。

---

## 0. 结论摘要

| 项 | 结论 |
|---|---|
| `PINCTRL_LPASS_LPI=y` + `PINCTRL_SM8250_LPASS_LPI=y` 能否成立 | **能**，但三条依赖必须同时满足，且必须**两条一起**置 y |
| 只改 `SM8250_LPASS_LPI` 会怎样 | Kconfig 会把它**压回 m**（依赖项是 tristate 且为 m），等于什么都没做 |
| provider probe 路径是否畅通 | 通，但会**静默 defer** 直到 `q6afe-clocks` 出现（依赖 PD→APR） |
| probe 需要哪些 DT 资源 | reg[0] 0x33c0000/0x20000、reg[1] 0x3550000/0x10000、clocks 两项——DTB 全部具备 |
| 是否"纯 pinctrl 实验" | **不是**。LPI pinctrl 的时钟直接取 q6afe-clocks 的 102/103（MACRO/DCODEC vote clk），任何 mux 写入都会触发 AFE vote |
| 四条 DAI Link 与 `qcom_snd_parse_of()` 是否匹配 | **匹配**，五项检查全过；另有两条新增证据（LPASS_MAX_PORT、swr 自注册 DAI） |
| v73b 能否验证扬声器 | **不能**。DTB 只有 WCD Capture 一条 BE，没有 playback BE |

---

## 1. Kconfig 依赖审计

### 1.1 源码原文（`drivers/pinctrl/qcom/Kconfig`）

```
config PINCTRL_LPASS_LPI
	tristate "Qualcomm LPASS LPI pin controller driver"
	select PINMUX
	select PINCONF
	select GENERIC_PINCONF
	select GENERIC_PINCTRL_GROUPS
	depends on PM_CLK
	depends on GPIOLIB

config PINCTRL_SM8250_LPASS_LPI
	tristate "Qualcomm SM8250 LPASS LPI pin controller driver"
	depends on ARM64 || COMPILE_TEST
	depends on PINCTRL_LPASS_LPI
```

### 1.2 依赖逐项核对（当前 stable-v1 基线配置）

| 符号 | 要求 | 当前值 | 判定 |
|---|---|---|---|
| `PM_CLK` | `depends on` | `y` | 满足 |
| `GPIOLIB` | `depends on` | `y` | 满足 |
| `PINMUX` | `select` | `y` | 满足 |
| `PINCONF` | `select` | `y` | 满足 |
| `GENERIC_PINCONF` | `select` | `y` | 满足 |
| `GENERIC_PINCTRL_GROUPS` | `select` | `y` | 满足 |
| `ARM64` | `depends on` | `y` | 满足 |

没有任何一条依赖会阻止 `=y`。

### 1.3 为什么必须两条一起改（这是最容易踩的坑）

`PINCTRL_SM8250_LPASS_LPI` 是 **tristate**，依赖的 `PINCTRL_LPASS_LPI` 也是 **tristate**。
Kconfig 规则：**一个 tristate 的最高取值受其依赖项当前取值限制**。

所以：

- `LPASS_LPI=m` + `SM8250_LPASS_LPI=y` → `olddefconfig` 会把后者**静默降为 m**。
  配置文件里写的是 `=y`，最终 `.config` 里是 `=m`，构建"成功"但等于没改。
- `LPASS_LPI=y` + `SM8250_LPASS_LPI=y` → 两者都保留 `=y`，驱动进 vmlinux。

**因此构建脚本必须在 `olddefconfig` 之后断言最终 `.config`，而不是相信输入文件。**
脚本 `scripts/build-candidate-v73a-lpi-pinctrl.sh` 已加三处硬断言：

```bash
grep -q '^CONFIG_PINCTRL_LPASS_LPI=y$'        "$cfg"   # 最终值
grep -q '^CONFIG_PINCTRL_SM8250_LPASS_LPI=y$' "$cfg"   # 最终值
grep -qE '^CONFIG_PINCTRL_(SM8250_)?LPASS_LPI=m$'      # 不得残留 =m
```

另加两层链接期断言，防止"配置对了但没进内核"：

```bash
aarch64-linux-gnu-nm -n vmlinux | grep -q ' lpi_pinctrl_probe$'   # 符号在内核里
aarch64-linux-gnu-nm -n vmlinux | grep -q 'sm8250_lpi_data'       # 变体数据也在
# 且 drivers/pinctrl/qcom/ 下不得出现 *lpass-lpi*.ko
```

### 1.4 为什么 `=m` 在本机等于不存在（再次确认）

- `ls /lib/modules/` 只有 9 个 `.ko`，vermagic `g71f4068`，与本机 `uname -r` 不匹配，全部加载失败；
- 没有 `/lib/modules/$(uname -r)/` 目录；
- `lsmod` 为空。

即本机没有可用的模块加载路径。这条对 v73a 是决定性的，也是为什么不能"只改一个字符试试"。

### 1.5 Makefile 层面的连带关系

```
drivers/pinctrl/qcom/Makefile
obj-$(CONFIG_PINCTRL_LPASS_LPI)        += pinctrl-lpass-lpi.o        # 公共库
obj-$(CONFIG_PINCTRL_SM8250_LPASS_LPI) += pinctrl-sm8250-lpass-lpi.o
```

公共库 `pinctrl-lpass-lpi.c` 导出 `lpi_pinctrl_probe` / `lpi_pinctrl_remove`（均为
`EXPORT_SYMBOL_GPL`），SM8250 具体驱动只提供变体数据并 `module_platform_driver()` 调用它。
两者同为 `=y` 时都进 built-in.a，符号解析正常；一 y 一 m 则直接不成立（见 §1.3）。

---

## 2. provider probe 路径审计

### 2.1 驱动侧的硬性要求，逐条对 DTB

| 要求 | 来源 | DTB 实际 | 判定 |
|---|---|---|---|
| compatible `qcom,sm8250-lpass-lpi-pinctrl` | `lpi_pinctrl_of_match` | 一致 | 通 |
| reg[0] TLMM 基址 | `devm_platform_ioremap_resource(pdev, 0)` | `<0x33c0000 0x20000>` | 通 |
| reg[1] slew 基址 | 同上，index 1 | `<0x3550000 0x10000>` | 通 |
| 是否需要 reg[1] | `sm8250_lpi_data.flags` **未**置 `LPI_FLAG_SLEW_RATE_SAME_REG` | 需要 → 已提供 | 通 |
| clocks | `of_pm_clk_add_clks()`，按 `clock-names` 逐个 `pm_clk_add` | `"core"`、`"audio"` 两项 | 通 |
| gpio-ranges | `devm_gpiochip_add_data` | `<&自身 0 0 14>` | 通 |

### 2.2 关键：这两个时钟来自哪里

DTB 里 LPI pinctrl 的时钟是：

```
clocks = <&q6afe_clocks 0x66 0x01>, <&q6afe_clocks 0x67 0x01>;   /* core, audio */
```

`#clock-cells = <2>`，两个 cell 是 `(id, attribute)`，解析在 `q6dsp_of_clk_hw_get()`：

- `0x66 = 102 = LPASS_HW_MACRO_VOTE`
- `0x67 = 103 = LPASS_HW_DCODEC_VOTE`
- attribute `0x01 = LPASS_CLK_ATTRIBUTE_COUPLE_NO`（合法值，上限为 `COUPLE_DIVISOR=3`）

这两个 id 在 `q6afe-clocks.c` 的 `q6afe_clks[]` 里确实存在（`Q6DSP_VOTE_CLK` 条目），
`Q6DSP_MAX_CLK_ID = 104`，索引 102/103 合法。所以不会出现 `Invalid clk specifier`。

**但这意味着 provider 的 probe 依赖 q6afe-clocks 已经注册**，而 q6afe-clocks 是
APR service 4:4 的子节点 `clock-controller`，只有 PD UP 之后 `of_register_apr_devices()`
建出这个平台设备才会 probe。链条：

```
audio_pd UP → apr 注册 4:4 → clock-controller 平台设备 → q6afe-clock probe
            → 注册 clk provider → 33c0000.pinctrl 的 probe 才可能成功
```

### 2.3 由此得出的重要结论：v73a 不是纯 pinctrl 实验

`lpi_pinctrl` 的每个 mux/config 操作都会 `pm_runtime_resume_and_get(pctrl->dev)`
（`pinctrl-lpass-lpi.c` 行 73/134/251/319），resume 走 `pm_clk_resume()` →
`clk_prepare_enable()` 那两个 vote 时钟 → `clk_vote_q6dsp_block()` →
**`q6afe_vote_lpass_core_hw()`**。

也就是说：只要 pinctrl 起来并且有人应用 state，**AFE vote 一定会被触发**
（`hw_block_id` = 3 = MACRO、4 = DCODEC）。

这不是设计选择，是这份 DTB 的连线决定的。两点后果必须写进判读：

1. v73a 会成为**第一个真正跑 vote 路径的版本**。上一轮"没有声卡 → 没人 request → vote 压根没发生"
   的结论在 v73a 之后不再成立——txmacro 自己的 probe 也会 `clk_prepare_enable(tx->macro/dcodec)`
   （`lpass-tx-macro.c:2321/2325`），即使没有声卡。
2. 若 vote 失败，失败会伪装成 pinctrl 失败：`pm_runtime_resume_and_get` 返回错误 →
   mux 写入返回错误 → `pinctrl_bind_pins()` 失败 → 驱动 probe 根本没进来。
   所以"pinctrl 没绑上"这个现象，可能是 vote 导致的，不能直接归因到配置或 DT。

### 2.4 provider probe 的失败签名表

| dmesg / sysfs 现象 | 含义 | 下一步 |
|---|---|---|
| 成功时**无任何打印** | 正常（驱动不打 success log） | 看 `devices_deferred` 是否已无 33c0000 |
| 一直留在 `devices_deferred`，无报错 | **静默 EPROBE_DEFER**：q6afe-clocks 还没起来 | 查 `PDR: Indication` 是否出现；查 clk_summary 有无 q6afe 时钟 |
| `Invalid clk specifier (102, 1)` | clock id 越界或属性非法 | 不该出现，出现即 DTB 与驱动版本不匹配 |
| probe 返回 `-ENOENT`（无显式打印） | clock id 存在但未注册 | 查 q6afe-clocks 的 `num_clks` 与实际表 |
| `TLMM resource not provided` | reg[0] 缺失 | DTB 被换过 |
| `Slew resource not provided` | reg[1] 缺失 | DTB 被换过 |
| `failed to add pin controller` | `devm_pinctrl_register` 失败 | 罕见，多半是内存/描述符问题 |
| `AFE failed to vote (3)` / `(4)` | **vote 失败**（`TIMEOUT_MS = 3000`，且 `afe->lock` 串行） | 先看 PD 是否 UP、APR 4:4 是否在，再查 AFE 侧 |

### 2.5 对"provider 绑定 ≠ state 可用"的回应

评审要求区分"有 driver"和"state 真能解析"。这两件事在代码里是分开的两步：

- `devm_pinctrl_get()` 走 phandle 找 provider，provider 未注册 → `-EPROBE_DEFER`；
- `pinctrl_lookup_state("default")` 找 `pinctrl-0` 指的 state 节点，节点不存在 → `-ENOENT`，
  且**不会 defer**（这是"DT 缺 state"与"provider 没起"的可区分点）。

我们已经确认 `pinctrl@33c0000` 下 `rx-swr-active-state`(0x75)、`tx-swr-active-state`(0x77)
节点齐全，因此预期路径是：**先 defer（无 provider），provider 起来后一次性成功**，
不会出现 `-ENOENT`。若真出现 `unable to find pinctrl state`，说明 state 节点在
DTB 里丢了，与 v73a 的配置改动无关。

---

## 3. 验收分层（按评审意见改写）

v73a 的验收**不以下游是否出声、甚至不以下游是否 probe 为准**：

| 层 | 判据 | 是否为必要条件 |
|---|---|---|
| **L1** | `33c0000.pinctrl` 绑定驱动：`/sys/bus/platform/devices/33c0000.pinctrl/driver` 存在，且已从 `devices_deferred` 消失 | **主判据** |
| **L2** | `3210000`/`3230000` 退出 deferred，`rxmacro`/`txmacro` 完成 probe | **次判据**（可因 vote 失败而卡住，此时 L1 仍可判成功） |
| **L3** | `wcd9380` 出现在 `/sys/bus/sdw/devices`，或出现明确的硬件初始化错误（reset/供电/地址） | **不算判据**，只是加分项 |

L3 的两种结果都不影响 L1/L2 的结论：SoundWire 控制器恢复与 WCD938x 自身
（reset-gpios、vdd-buck/rxtx/io、mic-bias）能否 probe 是两件事。

---

## 4. mrr-kona.c 的 DAI Link 完整性审计（为 v73b 准备）

### 4.1 DTB 实际结构（`out/candidate-v71-pd/…dtb` 反编译）

```
sound {
    compatible = "huawei,mrr-kona-snd";
    model = "Huawei MatePad Pro 10.8 2021 (MRR-W29)";
    pinctrl-0 = <&pri_mi2s_active>;      /* 属主 TLMM @f100000，已绑定 */
    qcom,tdm-max-slots = <4>;

    mm1-dai-link { link-name = "MultiMedia1"; cpu { sound-dai = <&q6asm 0>; }; }
    mm2-dai-link { link-name = "MultiMedia2"; cpu { sound-dai = <&q6asm 1>; }; }
    mm3-dai-link { link-name = "MultiMedia3"; cpu { sound-dai = <&q6asm 2>; }; }

    wcd-capture-dai-link {
        link-name = "WCD Capture";
        cpu      { sound-dai = <&q6afe_dais 120>; };                  /* 0x78 */
        codec    { sound-dai = <&wcd9380_codec 1>, <&swr_tx 0>, <&txmacro 0>; };
        platform { sound-dai = <&q6adm_routing>; };
    };
};
```

### 4.2 五项检查

| 检查项 | 证据 | 结论 |
|---|---|---|
| 三条 `MultiMedia1/2/3` 被解析成 DPCM FE | `qcom_snd_parse_of()`：`codec` 子节点缺失 → `link->codecs = &snd_soc_dummy_dlc; link->dynamic = 1` | 是 FE |
| `wcd-capture` 被解析成 DPCM BE | `platform` 与 `codec` 同时存在 → `no_pcm = 1; ignore_pmdown_time = 1` | 是 BE |
| cpu DAI ID 与 `TX_CODEC_DMA_TX_3` 一致 | cpu = `<&q6afe_dais 0x78>`；`TX_CODEC_DMA_TX_3 = 120` | 一致 |
| ID 是否越界 | `LPASS_MAX_PORT = SENARY_MI2S_TX + 1 = 149`；120 < 149 | 通过 |
| `q6adm-routing` 是否真注册 | `q6routing.c:1157` `of_device_id` = `"qcom,q6adm-routing"`，`CONFIG_SND_SOC_QDSP6_ROUTING=y` | 已注册 |
| 多 codec 解析 | `snd_soc_of_get_dai_link_codecs()` → `__snd_soc_of_get_dai_link_component_alloc()` + 逐项 `snd_soc_of_get_dlc()` | 支持任意个数 |

新增两条证据（评审未列，但决定 v73b 是否一次成功）：

1. **SoundWire 控制器自己注册 ASoC 组件**：`drivers/soundwire/qcom.c` 有
   `qcom_swrm_dai_component` 与 DAI 表，所以 `<&swr_tx 0>` 这个 codec 项能被解析；
   否则 `snd_soc_find_component()` 会在注册卡片时报 "codec not registered"。
2. **WCD938x 的 DAI 索引对得上**：`wcd938x_dais[]` 两个条目，
   index 0 = `wcd938x-sdw-rx`、index 1 = `wcd938x-sdw-tx`；DTB 用的是 `<&codec 1>`，
   正好是 **tx（录音）**，与 `wcd-capture` 相符。

四个 `#sound-dai-cells` 也都核过：`wcd9380-codec`、`soundwire@32[13]0000`、`txmacro`
均为 `<1>`，与 DTB 里的单参数写法一致，不会出现 phandle 解析错位。

### 4.3 必须提前记住的一条

**DTB 里只有一条 BE，而且是 capture。** 没有 `wcd-playback-dai-link`。
所以即使 v73b 成功注册声卡，也只能验证录音通路；扬声器（WCD938x RX + 4×AW88262）
没有任何 dai-link 承载。这条本来就排在 v74，现在把它写进 v73b 的预期里，避免届时误判。

---

## 5. 采集协议（v73a 上机后照做）

```sh
# 0. debugfs 未挂载时先挂，别把"路径不存在"当成"驱动失败"
mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
ls /sys/kernel/debug/devices_deferred

# 1. 落盘（console=tty0 loglevel=4，pr_info 不进串口，只有进 shell 才拿得到）
dmesg > /tmp/v73a.log

# 2. 关键切片
grep -Ei 'pinctrl|lpass|swr|soundwire|macro|defer|wcd938|probe|vote' /tmp/v73a.log

# 3. 分层证据
ls -l /sys/bus/platform/devices/33c0000.pinctrl/driver
cat /sys/kernel/debug/devices_deferred
ls /sys/bus/sdw/devices 2>/dev/null
cat /proc/asound/cards
grep -i 'lpass\|hw_vote\|macro\|dcodec' /sys/kernel/debug/clk/clk_summary
```

---

## 6. v73a 明确不改的东西

DTB（与 v71 逐字节相同）、`q6afe.c`（只有 0015 vote 修复）、`mrr-kona.c`（本轮不恢复）、
WCD938x / SoundWire 驱动源码、AW88262、remoteproc、ADSP 固件、bootargs。
保留 0017 的 QRTR/PDR 探针，使观测点与 v72b 完全一致——两个版本之间**只差两个配置符号**。
