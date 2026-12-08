# v73 构建前审计：machine driver 与 SoundWire 的真实缺口

日期：2026-11-16 22:30
前置：`docs/v72b-boot-result.md`（PDR 打通、H4 推翻）
范围：只审计，不构建、不刷机

---

## 0. 结论摘要

四句话：

1. **不需要从零写 machine driver。** v57/v59/v69 三份 `mrr-kona.c` 完全相同（319 行，md5 `00c1e80aad2e`），
   是 `sm8250.c` 的 MRR 变体，`compatible` 已含 `huawei,mrr-kona-snd`。依赖符号在当前树里**逐个核实存在**。
2. **不需要补 dai-link。** DTB 的 `sound` 节点里已经有 4 条：`mm1/mm2/mm3-dai-link`（FE）+ `wcd-capture-dai-link`（BE）。
   驱动只调 `qcom_snd_parse_of()` 就能解析出来。
3. **但只加驱动不会出卡。** `wcd-capture` 的 codec 组件是 `wcd9380-codec`，而它现在根本不出现——
   卡在 `CONFIG_PINCTRL_SM8250_LPASS_LPI=m` 且设备上没有模块目录。
4. 所以 v73 真正的两个改动都很小，且都是**配置级**：一个 `=m`→`=y`，一个新增 Kconfig 条目。

---

## 1. 源码考古：驱动是"丢失"，不是"没写过"

全盘搜索结果：

```
/home/whyyds/matepad-linux-build/mrr-v57-module/mrr-kona.c
/home/whyyds/matepad-linux-build/mrr-v59-module/mrr-kona.c
/home/whyyds/matepad-linux-build/mrr-v69-module/mrr-kona.c
/home/whyyds/mrr-audio-v57-build/mrr-v57-module/mrr-kona.c
/home/whyyds/mrr-audio-v57-kernel/sound/soc/qcom/mrr-kona.c
```

三份 `matepad-linux-build` 版本 **md5 完全一致**（`00c1e80aad2e`，319 行）——v57 到 v69 没有改动过。

树内还留着编译残留：`sound/soc/qcom/mrr-kona.o`、`snd-soc-mrr-kona.ko`、`.mod.c`。
`.ko` 的 modinfo 直接给出答案：

```
description: Huawei MRR-W29 Kona-compatible ASoC machine driver
alias: of:N*T*Chuawei,mrr-kona-sndC*
alias: of:N*T*Cqcom,qrb5165-rb5-sndcardC*
```

说明它是 sm8250 系 machine driver 的定制分支。但**Kconfig/Makefile 里已无 `MRR_KONA` 条目**，
源码也不在 `sound/soc/qcom/` 下。结论：v70 换基线时源码与配置一起丢了，只剩 `.o/.ko` 残骸。

### 1.1 它是薄驱动

`mrr_kona_platform_probe()` 只做四件事：

```c
card = devm_kzalloc(...);
snd_soc_card_set_drvdata(card, data);
ret = qcom_snd_parse_of(card);          /* 拓扑全从 DTS 来 */
card->driver_name = of_device_get_match_data(dev);
mrr_kona_add_be_ops(card);              /* 给 no_pcm==1 的 link 挂 BE ops */
return devm_snd_soc_register_card(dev, card);
```

**没有任何硬编码 dai-link。** 所以"复用还是重写"这个问题的答案很直接：复用。重写等于重抄这 319 行。

它比 `sm8250.c` 多出来的部分是 TDM 处理（`TDM_BCLK_RATE 6144000`、四槽位 `tdm_slot_offset[4]`、
`mrr_kona_tdm_snd_hw_params()`），对应 v57 设计里那四项 DBY 修复。当前 `wcd-capture` 走的是
`TX_CODEC_DMA_TX_3`（=120），**不是 TDM 链路**，所以这部分代码不会执行，先不构成风险。

---

## 2. DTS 与驱动是配套的

`dtc` 反编译 v72b DTB（`8abdbd8f…`）后的 `sound` 节点：

```
sound {
    compatible = "huawei,mrr-kona-snd";
    model = "Huawei MatePad Pro 10.8 2021 (MRR-W29)";
    qcom,tdm-max-slots = <4>;
    audio-routing = "AMIC1"…"TX SWR_ADC3","ADC4_OUTPUT";   /* 全 capture 路由 */

    mm1-dai-link { link-name = "MultiMedia1"; cpu { sound-dai = <0x103 0x00>; }; };
    mm2-dai-link { link-name = "MultiMedia2"; cpu { sound-dai = <0x103 0x01>; }; };
    mm3-dai-link { link-name = "MultiMedia3"; cpu { sound-dai = <0x103 0x02>; }; };

    wcd-capture-dai-link {
        link-name = "WCD Capture";
        cpu      { sound-dai = <0x104 0x78>; };                    /* 0x78 = 120 */
        codec    { sound-dai = <0x105 0x01 0x106 0x00 0x78 0x00>; };
        platform { sound-dai = <0x107>; };
    };
};
```

phandle 逐个落实（这才是判断"缺什么"的依据）：

| 引用 | 指向 | compatible | 当前状态 |
|---|---|---|---|
| `0x103` | `service@7/dais` | `qcom,q6asm-dais` | **已绑定** |
| `0x104` | `service@4/dais` | `qcom,q6afe-dais` | **已绑定** |
| `0x105` | `audio-codec` | **`qcom,wcd9380-codec`** | **不出现** |
| `0x106` | `soundwire@3230000`（TX） | `qcom,soundwire-v1.5.1` | **deferred** |
| `0x107` | `service@8/routing` | `qcom,q6adm-routing` | **已绑定** |
| `0x78` | `txmacro@3220000` | `qcom,sm8250-lpass-tx-macro` | **deferred** |

DAI ID：`0x78 = 120 = TX_CODEC_DMA_TX_3`（`qcom,q6dsp-lpass-ports.h:125`）。
Z 与评审给出的录音链路一致。

### 2.1 更正我上一轮的说法

我上一轮写的"先连 `q6asm-dai` ↔ WCD938x"是**错的**，评审纠正得对。实际拓扑是：

```
FE: q6asm-dais (MultiMedia1)  ← 应用 PCM
      ↓ DPCM 动态路由
BE: q6afe-dais TX_CODEC_DMA_TX_3  ← 硬件后端
      ↓
   swr_tx(0x106) + txmacro(0x78)
      ↓
   wcd9380-codec(0x105) → 模拟麦
```

DTS 已经是这个结构，不需要我再搭。三条 mm link 只有 `cpu`、没有 codec，正是 DPCM frontend 的正常写法。

---

## 3. 两个真实缺口

### 缺口 1：machine driver 没编进去

- `kernel.config` 里 `CONFIG_SND_SOC_MRR_KONA` **不存在**
- `sound/soc/qcom/Kconfig`、`Makefile` 无对应条目
- 源码不在树内（残骸在别处）

补法（三处，都很小）：

```
sound/soc/qcom/mrr-kona.c          ← 从 mrr-v69-module 复制
sound/soc/qcom/Kconfig             ← config SND_SOC_MRR_KONA
sound/soc/qcom/Makefile            ← obj-$(CONFIG_SND_SOC_MRR_KONA) += mrr-kona.o
kernel.config                      ← CONFIG_SND_SOC_MRR_KONA=y
```

依赖核实（全部通过）：

| 依赖 | 位置 | 状态 |
|---|---|---|
| `qcom_snd_parse_of()` | `common.c:26`，`CONFIG_SND_SOC_QCOM_COMMON=y` | ✓ |
| `qcom_snd_sdw_hw_free()` | `sdw.c:196`，`EXPORT_SYMBOL_GPL`，`QCOM_SDW=y` | ✓ |
| `qcom_snd_dp_jack_setup()` | `common.c:241` | ✓ |
| `qcom_snd_usb_offload_jack_setup()` | `usb_offload_utils.h`，`OFFLOAD_UTILS=y` | ✓ |
| `Q6AFE_LPASS_CLK_ID_PRI/TER_TDM_IBIT` | `qdsp6/q6afe.h:98/106` | ✓ |
| `q6tdm_set_tdm_slot()` | `q6afe-dai.c:153` | ✓ |

**与 v57 的关键差别**：v57 时 `QCOM_COMMON=m`、`QCOM_SDW=m`、`SM8250` 关闭，
所以需要把 helper 折进同一个 `.ko`（v57 设计文档明确写了这点，为避开 v52–v56 的 `Unknown symbol`）。
当前树全是 `=y`，**不存在这个问题**，直接 `=y` 编进去即可。

### 缺口 2：LPASS LPI pinctrl 是模块，而设备上装不了模块

```
CONFIG_PINCTRL_LPASS_LPI=m
CONFIG_PINCTRL_SM8250_LPASS_LPI=m      ← 关键
```

设备实况：

```
/sys/bus/platform/devices/33c0000.pinctrl/driver  → 不存在（无驱动）
lsmod                                             → 空
/lib/modules/                                     → 只有 9 个旧 .ko，无 pinctrl、无音频
find /lib/modules -name '*.ko' | wc -l            → 9
```

那 9 个 .ko 全是 `g71f4068cb254` 时代的（触摸、背光、f2fs、quota、overlay），
与当前内核 `g9814fb2a88ea` **vermagic 不匹配**，全部加载失败。没有标准
`/lib/modules/$(uname -r)/` 目录结构，所以 `=m` 的驱动在这台机器上**等于不存在**。

因果链（每一环都有设备端证据）：

```
PINCTRL_SM8250_LPASS_LPI=m 未加载
  → 33c0000.pinctrl 无 driver
  → rxmacro/txmacro 拿不到 pinctrl state
     （deferred: wait for supplier /soc@0/pinctrl@33c0000/rx-swr-active-state）
  → soundwire@3210000/3230000 deferred（supplier rxmacro/txmacro not ready）
  → wcd9380-codec 不出现
  → wcd-capture-dai-link 的 codec 组件缺失
  → snd_soc_register_card 必然失败
```

**注意：这不是 DTS 缺节点。** `pinctrl@33c0000` 下 `rx-swr-active-state`（phandle `0x75`）、
`tx-swr-active-state`（`0x77`）都定义完整，引脚/功能/驱动强度齐全。缺的是**provider 的驱动**。

补法：`CONFIG_PINCTRL_SM8250_LPASS_LPI=y`（连带 `CONFIG_PINCTRL_LPASS_LPI=y`）。

---

## 4. 为什么不能"只加 machine driver"

评审建议 v73 只碰 machine driver、不碰 SoundWire。这个原则我认同，但本次证据指向一个例外：
**SoundWire 这条不是 DTS 改动，是一个 `=m` 的配置项**，而且它是 machine driver 生效的**前置条件**。

如果 v73 只加驱动：
- 驱动会 probe（compatible 匹配）
- `qcom_snd_parse_of()` 会解析出 4 条 link
- 到 `snd_soc_register_card()` 时，`wcd-capture` 的 codec component（wcd9380）不存在
- 结果大概率是 `-EPROBE_DEFER` 然后永远等，`/proc/asound/cards` 仍然空

也就是说：**只加驱动，等于让一个新的东西去等一个已知缺失的东西，然后仍然无声卡**，
而且会让下一轮多一个"分不清是驱动写错还是 codec 没来"的歧义。

所以建议拆成两个可独立判读的构建，但都很小：

| 轮次 | 改动 | 唯一要看的证据 | 若成功 |
|---|---|---|---|
| **v73a** | `PINCTRL_SM8250_LPASS_LPI=y` + `PINCTRL_LPASS_LPI=y` | `33c0000.pinctrl` 有 driver；`3200000.rxmacro`/`3220000.txmacro` 绑定；`3210000/3230000.soundwire` 绑定；`/sys/bus/sdw/devices` 出现 `wcd9380` | SoundWire 链通，codec 就位 |
| **v73b** | 恢复 `mrr-kona.c` + Kconfig/Makefile + `=y` | `/proc/asound/cards` 出现卡；`/sys/kernel/debug/asoc` 有 4 条 link | 声卡注册成功 |

v73a 只有两个字符的改动，风险极低，而且它自己就能给出"SoundWire 是否真的能起来"这个独立结论。
若 v73a 后 wcd9380 仍不出现，说明问题在 macro/sdw 驱动本身，与 machine driver 无关——
这正是评审要的"可归因"。

---

## 5. 复用 `snd-sm8250` 还是独立驱动？

评审给的 A1/A2 两条路，我的判断是 **A2（独立驱动），但用的是现成的 mrr-kona.c**，理由：

| 维度 | A1：给 snd_sm8250 加 compatible | A2：恢复 mrr-kona.c |
|---|---|---|
| 改动量 | 1 行 | 3 处 + 1 个文件 |
| 冲突风险 | `sm8250.c` 是 `=y`，改它等于改主线，且它的 `.data` 表里没有 MRR | 独立文件，与 sm8250 共存互不影响 |
| 已知验证 | 无 | v57–v69 编过、`.ko` 里符号表干净 |
| TDM 定制 | 需要另加 | 已内置 |
| 回退 | 要还原主线文件 | 删掉 3 行即可 |

`CONFIG_SND_SOC_SM8250=y` 目前也在编（因为主线 MTP 的 compatible 在表里），
两个 driver 各认各的 compatible，不冲突。所以 A2 更干净。

---

## 6. 不混入本轮的三件事

| 问题 | 现状 | 为什么不混 |
|---|---|---|
| APR `idr_alloc -28`（4 条） | HELLO 触发服务重播 → 重复注册 | 与声卡无关；改 `apr.c` 会污染 v73 的归因 |
| 3× `geni_i2c` 缺 `qup-core` ICC | deferred 队列里 | 影响 I2C（可能关系到 AW88262），留到功放阶段 |
| 旧模块 vermagic 不匹配 | 9 个 `.ko` 全失败 | 与音频无关（触摸/背光/f2fs），单独处理 |

---

## 7. 构建前还需要确认的两点

1. `mrr-kona.c` 的 `#include "usb_offload_utils.h"` 等三个本地头，当前树里都存在（已核实：
   `common.h` 558 B、`sdw.h` 596 B、`usb_offload_utils.h` 912 B）。
2. `CONFIG_SND_SOC_QCOM_OFFLOAD_UTILS=y`，所以 `qcom_snd_usb_offload_jack_setup` 符号可见（已核实）。

若确认走 v73a → v73b 两轮，构建脚本可复用 `build-candidate-v72b-pd.sh` 的结构，
只改 config 片段与补丁集；不需要动 DTB（`8abdbd8f…` 继续用）。
