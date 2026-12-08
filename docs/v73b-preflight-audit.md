# v73b 构建前审计：恢复 MRR-KONA Machine Driver

日期：2026-11-16 23:00
基线：v73a（`out/candidate-v73a-lpi-pinctrl/`，已刷机、已验收 L1/L2/L3）
范围：**只审计，不构建、不打包、不刷机、不改设备、不改源码树**
证据标签：【源码】= 内核树/补丁原文；【设备】= v73a 真机实测；【推测】= 尚未验证

---

## 0. 结论摘要

**可以做，但有三处必须先记账，不能照抄历史脚本。**

| # | 结论 | 级别 |
|---|---|---|
| 1 | 三份历史源码 SHA256 完全一致，项目副本也一致（319 行，`a9b7d02a…3e68`） | 【源码】 |
| 2 | Kconfig 符号名是 `SND_SOC_MRR_KONA`，不是猜测——`kernel.config.diff` 里能看到它被 `olddefconfig` 丢弃的痕迹 | 【源码】 |
| 3 | **Makefile 不能沿用历史脚本的 `mrr-kona.o common.o sdw.o`**。那是 `=m` 的规避写法；`=y` 会让 `common.o`/`sdw.o` 进两个 composite object，vmlinux 链接时 `qcom_snd_parse_of` 重复定义 | 【源码】 |
| 4 | **`QRTR_DIAG_HELLO_SHOTS 0` 不能停掉 HELLO**。计数只在发送之后判断，`probe` 排的那次仍会发。必须加一行守卫 | 【源码】 |
| 5 | DTS 四条 DAI Link 全部能解析，DAI 索引与组件都对得上 | 【源码】【设备】 |
| 6 | 四个 APR 服务、六个 ASoC 组件、175 条 DAI 已全部就位 | 【设备】 |
| 7 | v73b 会**第一次**执行 `wcd938x_soc_codec_probe`（组件 `.probe` 只在卡实例化时跑，v73a 无卡）。卡注册失败的风险主要在这里，不在 machine driver | 【源码】【推测】 |

改动总量：**新增源码 1 个文件（319 行，原样复制）+ Kconfig 11 行 + Makefile 2 行 + smd.c 2 行**。DTB、PDR、APR、AFE、SoundWire、WCD938x 一律不动。

---

## 1. 历史源码核对

### 1.1 三版一致性

```
v57  319 行  a9b7d02aeb30e839a4d4f899950a9fe2d7c7576876421b93f7f59b4fd13e3e68
v59  319 行  a9b7d02aeb30e839a4d4f899950a9fe2d7c7576876421b93f7f59b4fd13e3e68
v69  319 行  a9b7d02aeb30e839a4d4f899950a9fe2d7c7576876421b93f7f59b4fd13e3e68
```

【源码】三者 byte-for-byte 相同（不只 MD5 相同，SHA256 也相同）。v57→v69 没有任何演进，说明这份驱动自 v57 定型后未再改动。

### 1.2 项目内副本

```
H:\matepad-linux\linux\sound\soc\qcom\mrr-kona.c
319 行  9654 字节  a9b7d02a…3e68   ← 与上表一致
```

【源码】项目目录里保留了正本。这是 `scripts/apply-mrr-kona-driver.py` 拷贝的源（第 8 行 `source = root / "linux/sound/soc/qcom/mrr-kona.c"`）。恢复时直接用这一份，不需要从 build 目录捞。

### 1.3 树内残留

```
sound/soc/qcom/mrr-kona.o              36296 B  Nov 13 02:09
sound/soc/qcom/.mrr-kona.o.cmd         80003 B
sound/soc/qcom/snd-soc-mrr-kona.mod.c  （含 MODULE_ALIAS of:N*T*Chuawei,mrr-kona-sndC*）
```

【源码】`.o` 与 `.cmd` 是 v38 时代树内构建的残留（`.cmd` 里 `-I/mnt/h/matepad-linux/out/kernel-audio-v38/...`）。当前构建是 `O=$KBUILD_OUTPUT` 的树外构建，这些残留**不参与编译**，无需删除；但它们会让 `git status` 之外的肉眼检查误以为驱动还在。**Kconfig/Makefile 里没有任何条目**（已 grep 确认为空）。

---

## 2. 恢复文件清单

| # | 文件 | 动作 | 规模 |
|---|---|---|---|
| 1 | `sound/soc/qcom/mrr-kona.c` | 新增（原样复制，零修改） | 319 行 |
| 2 | `sound/soc/qcom/Kconfig` | 插入 `config SND_SOC_MRR_KONA` | +11 行 |
| 3 | `sound/soc/qcom/Makefile` | 插入 2 行 | +2 行 |
| 4 | `net/qrtr/smd.c` | `HELLO_SHOTS 1→0` + 1 行守卫 | +2/-1 |
| 5 | `kernel.config` | `CONFIG_SND_SOC_MRR_KONA=y`（基线已有，需断言不被丢弃） | 0（恢复） |

**不新增** `common.o`/`sdw.o`/`lpass-cpu.o` 等任何 helper 到本驱动，理由见 §3.4。

---

## 3. Kconfig 与 Makefile 方案

### 3.1 符号名的证据链（不是猜的）

`out/candidate-v73a-lpi-pinctrl/kernel.config.diff` 末尾有一行：

```
--- /mnt/h/matepad-linux/out/stable-v1/kernel.config
+++ out/candidate-v73a-lpi-pinctrl/kernel.config
-CONFIG_SND_SOC_MRR_KONA=y
```

【源码】这证明两件事：
1. 符号名就是 **`CONFIG_SND_SOC_MRR_KONA`**；
2. **stable-v1 的配置里原本就带 `=y`**，是树内 Kconfig 条目被删后，`olddefconfig` 把它当未知符号丢弃了。

也就是说：v70 之后每一版（v70/v72a1/v72a1b/v72b/v73a）的 `kernel.config` 都少这一行，属于同一个根因，不是本轮新引入的漂移。

进一步，`scripts/apply-mrr-kona-driver.py`（第 19–29 行）保存了原始 Kconfig 文本，可直接复用，不需要重写。

### 3.2 Kconfig 精确文本

插入位置：`sound/soc/qcom/Kconfig` 第 242 行空行之后、**第 243 行 `config SND_SOC_X1E80100` 之前**（原脚本用的就是这个锚点）。

```
config SND_SOC_MRR_KONA
	tristate "Huawei MRR-W29 Kona audio machine driver"
	depends on QCOM_APR && SOUNDWIRE
	depends on COMMON_CLK
	select SND_SOC_QDSP6
	select SND_SOC_QCOM_COMMON
	select SND_SOC_QCOM_SDW
	help
	  MRR-W29 machine parameters for the mainline Q6/ASoC transport.

```

### 3.3 Makefile 精确两行

```
# 第 28 行 snd-soc-sm8250-y := sm8250.o 之后
snd-soc-mrr-kona-y := mrr-kona.o

# 第 42 行 obj-$(CONFIG_SND_SOC_SM8250) += snd-soc-sm8250.o 之后
obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o
```

### 3.4 为什么必须去掉 `common.o sdw.o`（关键）

历史脚本第 39–40 行写的是：

```make
# Keep the shared helpers in the same loadable object.
snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o
```

【源码】这是为 `=m` 服务的：模块只能解析已导出的符号，为了躲 `Unknown symbol`，把 helper 一起塞进同一个 `.ko`。`mrr-v69-module/Makefile` 更夸张：

```make
obj-m := snd-soc-mrr-kona.o
snd-soc-mrr-kona-y := mrr-kona.o common.o sdw.o lpass-cpu.o lpass-platform.o lpass-cdc-dma.o
```

v73b 是 `=y`，情况相反：

| | `=m` | `=y` |
|---|---|---|
| `common.o` 归属 | 只有 mrr-kona.ko 一份 | 已经在 `snd-soc-qcom-common.o` 里 |
| 若也写进 mrr-kona | 正常 | **`compare_symvers`/ld 阶段 `multiple definition of 'qcom_snd_parse_of'`** |

当前配置 `CONFIG_SND_SOC_QCOM_COMMON=y`、`CONFIG_SND_SOC_QCOM_SDW=y`【源码：kernel.config】，两个 helper 都已单独编入 vmlinux。所以 v73b 只能写 `snd-soc-mrr-kona-y := mrr-kona.o`。这一条如果照抄历史脚本，**构建一定在链接阶段失败**，不是警告。

### 3.5 依赖是否满足

| 依赖 | 当前值 | 是否满足 `=y` |
|---|---|---|
| `QCOM_APR` | `=y` | ✅ |
| `SOUNDWIRE` | `=y` | ✅ |
| `COMMON_CLK` | `=y` | ✅ |
| `SND_SOC_QDSP6`（select） | `=y` | ✅ |
| `SND_SOC_QCOM_COMMON`（select） | `=y` | ✅ |
| `SND_SOC_QCOM_SDW`（select） | `=y` | ✅ |
| `SND_SOC_QCOM_OFFLOAD_UTILS` | `=y` | ✅（见下） |

【源码】`usb_offload_utils.h` 用 `IS_ENABLED(CONFIG_SND_SOC_QCOM_OFFLOAD_UTILS)` 区分真实函数与 `-ENODEV` stub。`IS_ENABLED` 对 `=m` 也返回 1，所以**如果它是 `=m` 而本驱动 `=y`，会变成 vmlinux 引用模块符号 → 链接失败**。当前是 `=y`，安全。这条只在将来有人改这个 symbol 时才会咬人，记在这里。

### 3.6 与 `snd-sm8250` 共存

【源码】历史驱动的 `of_match_table` 是 `sm8250.c` 那张表的**拷贝**，只多一条：

```
fairphone,fp4-sndcard / fairphone,fp5-sndcard / qcom,qrb2210-sndcard
qcom,qrb4210-rb2-sndcard / qcom,qrb5165-rb5-sndcard   ← 与 sm8250.c 完全重复
huawei,mrr-kona-snd                                    ← 只有这一条是独有的
```

后果分析：
- 本机 DTB 的 `sound` 节点 compatible 是 `huawei,mrr-kona-snd`，只有本驱动匹配 → **无歧义**。
- 其余 5 个 compatible 属于别的板子，本机不会出现这些节点。
- 若有人在本内核上启动 qrb5165 等板子，两个驱动都会 match，platform bus 只绑先探成功的那个 → 结果不确定，但不会崩。

**结论：保留原样，不裁剪。** 裁剪虽然更干净，但违反"优先恢复原始源码、不重构"，且对 v73b 无收益。作为已知冗余记录在案。

---

## 4. 内核 ABI 兼容性

### 4.1 外部函数

| 符号 | 声明位置 | 实现位置 | 调用点 | 结论 |
|---|---|---|---|---|
| `qcom_snd_parse_of(card)` | `common.h:13` | `common.c:26`，`EXPORT_SYMBOL_GPL` | probe | ✅ 签名一致 |
| `qcom_snd_wcd_jack_setup(rtd, jack, bool*)` | `common.h:14` | `common.c:187` | `snd_init` default 分支 | ✅ |
| `qcom_snd_dp_jack_setup(rtd, jack, int)` | `common.h:16` | `common.c:241` | `snd_init` `DISPLAY_PORT_RX` | ✅ |
| `qcom_snd_sdw_startup(substream)` | `sdw.h:11` | `sdw.c:64` | `snd_startup` 尾部 | ✅ |
| `qcom_snd_sdw_prepare(substream, bool*)` | `sdw.h:14` | `sdw.c:126` | `snd_prepare` | ✅ |
| `qcom_snd_sdw_hw_free(substream, bool*)` | `sdw.h:18` | `sdw.c:196` | `snd_hw_free` | ✅ |
| `qcom_snd_sdw_shutdown(substream)` | `sdw.h:13` | `sdw.c:188` | `.shutdown` | ✅ |
| `qcom_snd_usb_offload_jack_setup/remove` | `usb_offload_utils.h:10,13` | `usb_offload_utils.c`（`=y`） | `snd_init/exit` | ✅ |

【源码】八个符号全部存在、参数完全一致。`=y` 下不需要 `EXPORT_SYMBOL`。

### 4.2 常量

| 常量 | 值 | 用途 | 结论 |
|---|---|---|---|
| `AFE_PORT_MAX` | `LPASS_MAX_PORT` = `SENARY_MI2S_TX+1` = **149** | `bool stream_prepared[AFE_PORT_MAX]` | ✅ `q6afe.h:7` |
| `DISPLAY_PORT_RX` | **104** | `switch (cpu_dai->id)` | ✅ cpp 展开确认 |
| `USB_RX` | **136** | 同上 | ✅ |
| `TX_CODEC_DMA_TX_3` | **120** | `be_hw_params_fixup` 的 4 声道判定 | ✅ cpp 展开确认 |
| `PRIMARY_TDM_RX_0 … QUINARY_TDM_TX_7` | 区间 | `snd_hw_params` 区间判断 | ✅ |
| `Q6AFE_LPASS_CLK_ID_PRI/TER_TDM_IBIT` | — | TDM `set_sysclk` | ✅ `q6afe.h:98/106` |

【源码】`stream_prepared[120]` 在 149 以内，无越界。

### 4.3 结构体字段

| 字段 | 位置 | 结论 |
|---|---|---|
| `snd_soc_dai_link.no_pcm` | `soc.h:91`（bitfield） | ✅ `link->no_pcm == 1` 可用 |
| `.init` / `.exit` | `soc.h:53/56` | ✅ |
| `.be_hw_params_fixup` | `soc.h:59` | ✅ 未被改名 |
| `.stream_name` | `soc.h:4` | ✅ |
| `.codecs` / `.num_codecs` | `soc.h:26/27` | ✅ |

【源码】`dpcm_playback` / `dpcm_capture` 这两个字段在本树 **已不存在**（`grep` 于 `include/sound/soc.h` 无命中，`soc-pcm.c` 也不用）。本驱动没有引用它们，**无编译影响**。BE 方向改为由 DAPM 图推导——这条影响 v74 能否真正跑数据流，不影响 v73b 注册声卡。【推测】

### 4.4 ASoC 新式 API

`snd_soc_rtd_to_cpu`、`snd_soc_substream_to_rtd`、`for_each_rtd_codec_dais`、`for_each_card_prelinks`、`SND_SOC_DAIFMT_BP_FP`、`snd_soc_dai_set_channel_map`、`devm_snd_soc_register_card` —— 全部在 `include/sound/soc.h` / `soc-dai.h` 中【源码】。

**结论：无 `Unknown symbol`、无重复定义（前提是 §3.4 已遵守）、无参数不匹配、无遗漏链接依赖。**

---

## 5. DTS 四条 DAI Link 逐项匹配

DTB：`sm8250-huawei-mrr-w29-gpu-audio-capture-v71-pd.dtb`（`8abdbd8f…`），v73b 沿用，**不改**。

### 5.1 phandle 指认

| phandle | 节点 | compatible | `#sound-dai-cells` |
|---|---|---|---|
| `0x103` | `service@7/dais` | `qcom,q6asm-dais` | 1 |
| `0x104` | `service@4/dais` | `qcom,q6afe-dais` | 1 |
| `0x105` | `audio-codec` | `qcom,wcd9380-codec` | 1 |
| `0x106` | `soundwire@3230000` | TX SoundWire 控制器 | 1 |
| `0x107` | `service@8/routing` | `qcom,q6adm-routing` | **0** |
| `0x78` | `txmacro@3220000` | `qcom,sm8250-lpass-tx-macro` | 1 |
| `0x102` | `pri-mi2s-active-state` | （pinctrl state，非组件） | — |

【源码】全部来自 dtc 反编译 + 逐节点回溯。

> 注意 `0x78` 在两处出现且含义不同：`cpu { sound-dai = <0x104 0x78> }` 里是 **DAI id 120**；`codec { … <0x78 0x00> }` 里是 **phandle**。数值巧合，别混。

### 5.2 逐条匹配

| # | link-name | 判定 | cpu | codec | platform | 结论 |
|---|---|---|---|---|---|---|
| 1 | `MultiMedia1` | FE | `<q6asm-dais 0>` → `MultiMedia1` | 无 | 无 | ✅ `dynamic=1`，`codecs=dummy`（`common.c:145-149`） |
| 2 | `MultiMedia2` | FE | `<q6asm-dais 1>` → `MultiMedia2` | 无 | 无 | ✅ |
| 3 | `MultiMedia3` | FE | `<q6asm-dais 2>` → `MultiMedia3` | 无 | 无 | ✅ |
| 4 | `WCD Capture` | BE | `<q6afe-dais 120>` → `TX_CODEC_DMA_TX_3` | 3 个（见下） | `<q6adm-routing>` | ✅ `no_pcm=1`（`common.c:140-142`） |

FE 判定依据【源码】`common.c:143-150`：`else`（无 codec 子节点）→ `codecs = &snd_soc_dummy_dlc`、`dynamic = 1`。DT 里 mm1/2/3 确实只有 `cpu` 子节点，无 `codec`/`platform` → 正确落进 DPCM 前端分支。

BE 的 3 个 codec 逐个核对：

| 序号 | DT | 组件 | DAI 索引 → 名 | 方向/能力 | 结论 |
|---|---|---|---|---|---|
| 0 | `<0x105 1>` | `audio-codec`（wcd938x） | `[AIF1_CAP]` = **`wcd938x-sdw-tx`** | capture，1–4 ch，8–192 kHz | ✅ 与 `be_hw_params_fixup` 的 `channels=4` 一致 |
| 1 | `<0x106 0>` | `soundwire@3230000` | `SDW Pin0` | **playback**，1 ch，48 kHz | ⚠️ 见 §5.3 |
| 2 | `<0x78 0>` | `txmacro@3220000` | `tx_macro_tx1` | 由 macro 驱动注册 | ✅ |

DAI 索引解析规则【源码】`soc-core.c:3429 snd_soc_get_dlc()`：按 `of_node` 找组件，再用 `args[0]` 作为 DAI 表下标。所以 `<… 1>` 一定取 `wcd938x_dais[1]`，即 `AIF1_CAP`（`wcd938x.c:3318`）。索引越界会返回 `-EINVAL`，`common.c` 会打印 `codec dai not found`。

### 5.3 一个必须记录的疑点（不影响 v73b）

【源码】`SDW Pin0` 是 **playback** DAI（`qcom.c:1396-1400`：`i < num_dout_ports → playback`），却出现在 **capture** 的 BE 里。这是厂商 DTS 原样，不是我改的，也不在 v73b 的修改范围内。

【推测】因为 `dpcm_playback/dpcm_capture` 字段已从内核移除，方向由 DAPM 推导，这条 playback DAI 可能根本不参与 capture 通路的连接判定；也可能在 v74 开流时暴露。**现在无法判定，留到 v74。**

### 5.4 `sound` 节点头部

```
compatible = "huawei,mrr-kona-snd"     ← 与驱动 of_match 第 6 条精确相等
model      = "Huawei MatePad Pro 10.8 2021 (MRR-W29)"   ← card->name
status     = "okay"
pinctrl-0  = <0x102>   ← pri-mi2s-active-state
audio-routing = …（22 对）
```

【源码】`common.c:32` 用 `snd_soc_of_parse_card_name(card, "model")`；`audio-routing` 由 `common.c:53` 解析。【设备】v73a 中 `audio-routing` 未产生解析错误（那时无卡，未解析——**这条其实还没验证过**）。

`pinctrl-0` 那条：`pri-mi2s-active-state` 把 `gpio138/139/141…` 切到 `mi2s0_sck/ws/data0`。本机不用 MI2S，属惰性占用；但**若该 state 应用失败，`sound` probe 会以 pinctrl 错误失败**。届时日志会是 `sound sound: … pinctrl` 相关报错，而不是 ASoC 报错——别误判成 machine driver 的问题。

---

## 6. 组件注册核对（设备实测）

【设备】v73a 真机，`/sys/kernel/debug/asoc/dais` 共 **175** 条，`components` 如下：

```
3230000.soundwire / audio-codec / 3210000.soundwire / 3220000.txmacro / 3200000.rxmacro
3370000.codec
17300000.remoteproc:glink-edge:apr:service@8:routing
17300000.remoteproc:glink-edge:apr:service@7:dais
17300000.remoteproc:glink-edge:apr:service@4:dais
snd-soc-dummy ×2
```

DT 引用的 6 个节点**全部在位**，`of_node` 名字逐一对上。关键 DAI：

| DT 引用 | 设备上是否存在 | 证据 |
|---|---|---|
| `MultiMedia1/2/3` | ✅ | `dais` 列表第 21–23 行 |
| `TX_CODEC_DMA_TX_3` | ✅ | `dais` 第 168 行（`RX/TX_CODEC_DMA` 段第 8 条） |
| `SDW Pin0` | ✅ ×2 | 两个控制器各 5 条（`SDW Pin0..4`） |
| `wcd938x-sdw-rx` / `wcd938x-sdw-tx` | ✅ | 紧接在两组 `SDW Pin` 之间 |
| `tx_macro_tx1` | ✅ | `tx_macro_tx1/2/3` 组首条 |
| `q6adm-routing` | ✅ | 作为 **platform** 使用，`common.c:127` 只用 `of_parse_phandle` 取节点，**不要求注册 DAI** |

【设备】结论：`qcom_snd_parse_of()` 的四条 link 不会在 `snd_soc_of_get_dlc()` 处卡住或 `-EINVAL`。

【源码】`q6adm` 是 `#sound-dai-cells = <0x00>`，与 platform 只用 phandle 的用法一致。

---

## 7. QRTR HELLO 停用

### 7.1 当前实现

`net/qrtr/smd.c`【源码】：

```c
#define QRTR_DIAG_HELLO_SHOTS		1
#define QRTR_DIAG_HELLO_DELAY		(3 * HZ)

static void qcom_smd_qrtr_hello_work(struct work_struct *work)
{
	qdev->hello_attempt++;
	rc = qrtr_endpoint_send_hello(&qdev->ep);          /* ← 无条件先发 */
	pr_info("qrtr-smd: HELLO %u/%u done, rc=%d\n", ...);
	if (!qdev->removing && qdev->hello_attempt < QRTR_DIAG_HELLO_SHOTS)
		schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_INTERVAL);
}

/* probe 末尾 */
INIT_DELAYED_WORK(&qdev->hello_work, qcom_smd_qrtr_hello_work);
schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);   /* ← 无条件排 */
```

### 7.2 回答你的问题：`= 0` **不能**完全禁止

【源码】计数器只在**发送之后**判断，`probe` 里那次 `schedule_delayed_work` 也是无条件的。所以：

- `SHOTS=0` → work 仍会在 +3 s 执行 → **仍会发 1 次 HELLO** → 仍会触发 DSP 重播 NEW_SERVER。
- `SHOTS=0` 唯一的效果是"不再排第二次"，而 `SHOTS=1` 本来也不排第二次。

**换句话说，`1→0` 在行为上是完全等价的，什么都不会改变。** 这是本轮审计最容易踩的坑。

### 7.3 建议的最小改动（2 行）

```diff
-#define QRTR_DIAG_HELLO_SHOTS		1
+#define QRTR_DIAG_HELLO_SHOTS		0
@@ qcom_smd_qrtr_probe
 	INIT_DELAYED_WORK(&qdev->hello_work, qcom_smd_qrtr_hello_work);
-	schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);
+	if (QRTR_DIAG_HELLO_SHOTS)
+		schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);
```

【源码】`QRTR_DIAG_HELLO_SHOTS` 是编译期常量，这条 `if` 在 `=0` 时被编译器整段消除，运行时零开销。等价写法是在 work 函数开头加 `if (!QRTR_DIAG_HELLO_SHOTS) return;`，两种都行；我建议前者——**根本不排队**，比"排了再空转"更干净。

### 7.4 停用是否影响 QRTR / PDR / ADSP

| 问题 | 结论 | 依据 |
|---|---|---|
| 是否仍正常创建并注册 endpoint？ | 是，完全不受影响 | 【源码】`qrtr_endpoint_register()` 在 `schedule_delayed_work` 之前，未改动 |
| 是否改变正常 QRTR 通信？ | 否 | 【源码】`af_qrtr.c`/`ns.c`/`qrtr_node_enqueue` 一行未动；只删我们自己加的定时器 |
| 是否影响 ADSP 启动？ | 否 | 【设备】HELLO 在 **4.0648 s** 才发出，而 ADSP 的 HELLO/NEW_SERVER 在 **1.1 s** 就完成了；时序上 HELLO 不可能是前置条件 |
| 是否影响 PDR / audio_pd？ | 否 | 【设备】v73a 的 `PDR: Indication … 0x1fffffff` 在 **0.948 s**，早于 HELLO 3.1 s；且 v70/v71 **完全没有**诊断 HELLO 时 ADSP 照常启动、APR 照常注册 |
| 是否保留观测能力？ | 部分保留 | 【源码】`qrtr: RX …` 与 `NEW_SERVER` 解码打印（0017 的另一半）不动 |

### 7.5 停用后的直接收益（有实证）

【设备】v73a 时间线：

```
4.064834  qrtr: HELLO enqueue node=5 … len=20
4.064960  qrtr: HELLO xmit returned 0
4.066894  qcom,apr …: idr_alloc failed: -28     ← +2 ms
4.068027  qcom,apr …: idr_alloc failed: -28
4.069008  qcom,apr …: idr_alloc failed: -28
4.069964  qcom,apr …: idr_alloc failed: -28
```

因果非常清楚：HELLO → DSP 重播 8 条 NEW_SERVER + 1 条 DATA → APR 二次注册 → `idr_alloc` ENOSPC ×4。停掉 HELLO，这 4 条噪声和二次注册一起消失，日志会干净到只剩一次 `Adding APR/GPR dev`。这也顺手让 §6 的组件核对不再有"设备被重建过"的干扰。

---

## 8. 风险清单

### 8.1 编译 / 链接

| 风险 | 概率 | 症状 | 处置 |
|---|---|---|---|
| Makefile 照抄 `common.o sdw.o` → 重复定义 | **高（若照抄历史脚本）** | `multiple definition of 'qcom_snd_parse_of'`，vmlinux 链接失败 | 按 §3.3 只写 `mrr-kona.o` |
| `CONFIG_SND_SOC_MRR_KONA` 被 `olddefconfig` 再丢一次 | 低 | `kernel.config` 里查不到该行；驱动不编 | 构建脚本必须在 `olddefconfig` **之后**断言 `=y`（v73a 已用同样手法断言 pinctrl） |
| `CONFIG_WERROR` 把警告变错误 | 极低 | `-Werror` 报错 | 【源码】`kernel.config` 无 `CONFIG_WERROR=y`，不生效 |
| 头文件路径 `"qdsp6/q6afe.h"` 找不到 | 无 | `No such file` | 【源码】相对源文件目录，存在 |

### 8.2 启动 / 注册

| 风险 | 概率 | 症状（可直接 grep） | 说明 |
|---|---|---|---|
| **`wcd938x_soc_codec_probe` 首次执行失败** | **中** | `mbhc initialization failed` / `Failed to request … WD interrupt` / `wait for init timeout` | 【源码】组件 `.probe` 在卡实例化时才跑，v73a 无卡 → 从未执行。失败点可能来自 SoundWire slave init、EFUSE 读、3 个 watchdog IRQ、`wcd938x_mbhc_init` 任一环节。**这属于 codec 问题，不是 machine driver 问题** |
| `link->init` → `wcd_mbhc_start` 返回非 0 | 中 | `Failed to set jack: %d` | 【源码】`common.c:225-232`：`rval != 0 && rval != -ENOTSUPP` → 直接返回错误 → 卡注册失败。`wcd938x_codec_set_jack` 会把 `wcd_mbhc_start` 的错误往上抛 |
| `sound` 的 `pinctrl-0` 应用失败 | 低 | `pinctrl` 相关 probe 错误 | 见 §5.4 |
| `qcom_snd_parse_of` 解析失败 | 低 | `error getting cpu dai name` / `codec dai not found: -22` | 已逐项排除（§5、§6） |
| 卡注册成功但无声卡 | 低 | `/proc/asound/cards` 空 | 若 `snd_soc_register_card` 返回错误会有明确打印 |

**判断纪律**：v73b 的目标是"卡出现"，不是"出声"。若卡注册失败，先按错误串定位是 machine driver（`mrr_kona_*`）还是 codec/SoundWire — **不要因为失败就去改 machine driver**。

### 8.3 已知不影响但会出现在日志里的

- `din-ports/dout-ports mismatch`（两条控制器对称）——DT 0-based vs 硬件 1-based，v73a 已确认无害。
- `Unsorted reg_defaults`（wcd938x regmap）——通用提示。
- `geni_i2c qup-core ICC` deferred ×3——与音频无关的老问题。

---

## 9. 精确预期 diff

### 9.1 `sound/soc/qcom/mrr-kona.c`（新增）

```
整文件复制 H:\matepad-linux\linux\sound\soc\qcom\mrr-kona.c
319 行 / 9654 字节 / sha256 a9b7d02aeb30e839a4d4f899950a9fe2d7c7576876421b93f7f59b4fd13e3e68
零修改（不改 compatible 表、不改 ops、不改 fixup）
```

### 9.2 `sound/soc/qcom/Kconfig`

```diff
@@ 第 242 行空行之后、243 行 config SND_SOC_X1E80100 之前 @@
 	  SC7280 SoC-based systems.
 	  Say Y or M if you want to use audio device on this SoCs.
 
+config SND_SOC_MRR_KONA
+	tristate "Huawei MRR-W29 Kona audio machine driver"
+	depends on QCOM_APR && SOUNDWIRE
+	depends on COMMON_CLK
+	select SND_SOC_QDSP6
+	select SND_SOC_QCOM_COMMON
+	select SND_SOC_QCOM_SDW
+	help
+	  MRR-W29 machine parameters for the mainline Q6/ASoC transport.
+
 config SND_SOC_X1E80100
 	tristate "SoC Machine driver for X1E80100 boards"
```

### 9.3 `sound/soc/qcom/Makefile`

```diff
@@ 第 28 行 @@
 snd-soc-sm8250-y := sm8250.o
+snd-soc-mrr-kona-y := mrr-kona.o
 snd-soc-sc8280xp-y := sc8280xp.o
@@ 第 42 行 @@
 obj-$(CONFIG_SND_SOC_SM8250) += snd-soc-sm8250.o
+obj-$(CONFIG_SND_SOC_MRR_KONA) += snd-soc-mrr-kona.o
 obj-$(CONFIG_SND_SOC_QCOM_COMMON) += snd-soc-qcom-common.o
```

### 9.4 `net/qrtr/smd.c`

```diff
-#define QRTR_DIAG_HELLO_SHOTS		1
+#define QRTR_DIAG_HELLO_SHOTS		0
@@ qcom_smd_qrtr_probe @@
 	INIT_DELAYED_WORK(&qdev->hello_work, qcom_smd_qrtr_hello_work);
-	schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);
+	if (QRTR_DIAG_HELLO_SHOTS)
+		schedule_delayed_work(&qdev->hello_work, QRTR_DIAG_HELLO_DELAY);
```

### 9.5 `kernel.config`

```diff
（相对 stable-v1 基线，v73b 应恢复这一行；v73a 及之前各版均缺失）
+CONFIG_SND_SOC_MRR_KONA=y
```

### 9.6 明确**不**做的事

- 不动 DTB（继续 `8abdbd8f…`）
- 不动 PDR / APR / `q6afe.c` / `q6asm` / `q6adm` / SoundWire / WCD938x / txmacro / rxmacro
- 不动 `QRTR_DIAG_HELLO_DELAY` / `INTERVAL`（保留原值，避免无意义 diff）
- 不删 `QRTR_DIAG_HELLO_*` 宏（保留可观测结构，只把入口关掉）
- 不裁 `of_match_table` 的 5 条重复项（§3.6）
- 不碰 `q6afe-vote`（0015 保持）

---

## 10. 验收判据

**分层，不要把后一层当条件。**

| 层 | 判据 | 命令 |
|---|---|---|
| **L0 启动** | 进 shell，无 RCU stall，`dmesg` 可落盘 | `uname -r; uptime` |
| **L1 驱动 probe** | `sound sound: MRR Kona machine: four-slot TDM at 6144000 Hz` | `dmesg \| grep -i "MRR Kona"` |
| **L2 卡注册** | `/proc/asound/cards` 出现 `Huawei MatePad Pro 10.8 2021 (MRR-W29)` | `cat /proc/asound/cards` |
| **L3 链路成型** | `debugfs/asoc/<card>/` 下有 4 条 pcm（`MultiMedia1/2/3`、`WCD Capture`） | `ls /sys/kernel/debug/asoc/*/` |
| **L4 DAI 绑定** | `WCD Capture` 的 codec 列表含 `wcd938x-sdw-tx` / `SDW Pin0` / `tx_macro_tx1` | `cat /sys/kernel/debug/asoc/<card>/dais` |

顺带要确认的两条"干净度"指标：

- `dmesg | grep -c "qrtr: HELLO"` → **0**
- `dmesg | grep -c "idr_alloc failed"` → **0**
- `dmesg | grep -c "Adding APR/GPR dev"` → **4**（不再是 8）

采集（`console=tty0 loglevel=4`，`pr_info` 不进串口，必须先落盘）：

```sh
dmesg > /tmp/v73b.log
gzip -c /tmp/v73b.log | base64 -w0 > /tmp/v73b.b64
cat /proc/asound/cards > /tmp/v73b.cards
ls /sys/kernel/debug/asoc > /tmp/v73b.asoc
cat /sys/kernel/debug/devices_deferred >> /tmp/v73b.asoc
```

---

## 11. 回滚

| 场景 | 动作 |
|---|---|
| 刷入后不进 shell / 卡死 | `out/dualboot-mrr-w29-v61/`，recovery `8f90b669…1eb0` |
| 进 shell 但卡注册失败 | 保留日志即可，**先不回滚**；失败信息本身就是 v73b 的产出 |
| 需要退回 v73a 对照 | `out/dualboot-mrr-w29-v73a/`，recovery `dec81d35…119f` |
| 需要退回 v72b 对照 | `out/dualboot-mrr-w29-v72b/`，recovery `9656e857…3560` |

三者 vbmeta 都是同一份 `fa71290a…0d58`，回滚只需刷 recovery 一个分区。

源码树回滚：`git -C ~/matepad-linux-kernel checkout -- sound/soc/qcom/Kconfig sound/soc/qcom/Makefile net/qrtr/smd.c && rm -f sound/soc/qcom/mrr-kona.c`。
`mrr-kona.o`/`.mrr-kona.o.cmd` 的旧残留不动（不参与 O= 构建）。

---

## 12. 待你确认的三处决策

1. **HELLO 关停方式**：按 §7.3 加 1 行守卫（推荐），还是干脆把 0017 里 HELLO 那半段整体回退（diff 更大，但更彻底）？
2. **`of_match_table` 的 5 条重复**：保留（推荐，忠于原源码）还是裁成只留 `huawei,mrr-kona-snd`？
3. **`kernel.config` 断言位置**：构建脚本在 `olddefconfig` 后强制检查 `CONFIG_SND_SOC_MRR_KONA=y`，还是也允许 `=m` 兜底？（建议强制 `=y`，本机没有模块目录，`=m` 等于不存在 —— 这条 v73a 已经吃过一次亏）

确认后我按 §9 出构建脚本，先跑一次构建（不打包、不刷机），再决定是否打包。
