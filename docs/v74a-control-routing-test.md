# v74-A：ALSA Mixer Control 路由验证

设备：MRR-W29 / SM8250-AC，运行 v73b 内核（未重建、未刷机）
时间：2026-11-16
范围：只改 1 个 ALSA control，零内核改动、零 DTB 改动

---

## 0. 结论

**写一个 mixer control，DPCM 的 BE 发现就通了。**

| 项 | 结果 |
|---|---|
| 目标 control | `MultiMedia1 Mixer TX_CODEC_DMA_TX_3`（numid 708，BOOLEAN，0→1）|
| DAPM path | 写入后 `MultiMedia1 Mixer` 出现 `in "TX_CODEC_DMA_TX_3"`，BE 侧出现对称 `out` |
| PCM open（control=0）| **-22 EINVAL** |
| PCM open（control=1）| **0（成功）**，`HW_REFINE rc=0` |
| 因果性 | A/B 双向验证：0→断开+open 失败；1→接通+open 成功 |
| 下一个阻塞点 | `hw_params` = -22，**SoundWire link resume 失败**（`swrm_wait_for_wr_fifo_avail err write overflow`）|

一句话：v74 卡住的地方不是驱动缺陷，是**标准 ASoC 行为**——DPCM 的 FE→BE 连接由 mixer control 建立，而这个 control 从来没人打开（Android 侧由 UCM/tinymix 负责）。

---

## 1. 第一阶段：源码审计

### 1.1 widget 与 control 的定义

`q6routing.c:941`

```c
SND_SOC_DAPM_MIXER("MultiMedia1 Mixer", SND_SOC_NOPM, 0, 0,
		   mmul1_mixer_controls, ARRAY_SIZE(mmul1_mixer_controls)),
```

`q6routing.c:713`

```c
static const struct snd_kcontrol_new mmul1_mixer_controls[] = {
	Q6ROUTING_TX_MIXERS(MSM_FRONTEND_DAI_MULTIMEDIA1) };
```

`q6routing.c:132` 宏展开后每一条是：

```c
SOC_SINGLE_EXT("TX_CODEC_DMA_TX_3", TX_CODEC_DMA_TX_3,
	       MSM_FRONTEND_DAI_MULTIMEDIA1, 1, 0,
	       msm_routing_get_audio_mixer, msm_routing_put_audio_mixer)
```

`SOC_SINGLE_EXT` = `SOC_SINGLE_VALUE(xreg=120, xshift=0, rshift=0, max=1, invert=0)`。

- `TX_CODEC_DMA_TX_3` = **120**（`include/dt-bindings/sound/qcom,q6dsp-lpass-ports.h:125`）
- `MSM_FRONTEND_DAI_MULTIMEDIA1` = **0**（`include/dt-bindings/sound/qcom,q6asm.h:5`）

即：**control 名是 BE 名，`reg` 是 BE id（120），`shift` 是 FE 序号（MM1=0）**。【源码】

### 1.2 用户空间看到的名字

`dapm_create_or_share_kcontrol()`（`soc-dapm.c:1171`）对 `snd_soc_dapm_mixer` 取
`wname_in_long_name = kcname_in_long_name = true`，最终名字是 `"%s %s"`（widget 名 + 控件名）：

```
MultiMedia1 Mixer TX_CODEC_DMA_TX_3
```

不是 `TX_CODEC_DMA_TX_3`。【源码 + 设备实测一致】

### 1.3 get / put 的真实语义

`q6routing.c:468` get：

```c
int session_id = mc->shift;                     /* FE 序号 */
struct session_data *session = &priv->sessions[session_id];
if (session->port_id == mc->reg) ucontrol->value.integer.value[0] = 1;
```

`q6routing.c:487` put：

```c
int be_id = mc->reg;                            /* 120 */
int session_id = mc->shift;                     /* 0 */
session->port_id = be_id;
snd_soc_dapm_mixer_update_power(dapm, kcontrol, 1, update);
```

三点必须记清：

1. **它不是"多选 mixer"，是"单选 mux"**——`session->port_id` 只有一个槽位。给同一个 FE 再打开另一个 BE，前一个会自动读回 0。
2. **put 完全不碰 ADM**。它只做 `port_id` 赋值 + DAPM 重算。
3. **put 的返回值不可信**：`snd_soc_dapm_mixer_update_power()` 的返回值被丢弃，函数末尾无条件 `return 1`。所以"写成功"不等于"path 连上了"，必须查 debugfs 才作数。

### 1.4 put 之后 DAPM 是怎么翻转的

```
snd_soc_dapm_mixer_update_power()      soc-dapm.c:2742
  └─ dapm_mixer_update_power()         soc-dapm.c:2695
       └─ dapm_kcontrol_for_each_path() → dapm_connect_path(path, 1, "mixer update")
       └─ dapm_power_widgets()
  └─ if (ret > 0) snd_soc_dpcm_runtime_update(card)
```

`dapm_kcontrol_for_each_path()` 遍历的是 `dapm_new_mixer()` 阶段通过
`dapm_kcontrol_add_path()` 挂到 kcontrol 上的 path 列表。找不到 path 时 `found=0`，
函数返回 0，**不触发 DPCM 更新**——这正是 1.3 第 3 点说的"不可信"。

### 1.5 为什么初始状态一定是断开

这是本轮最关键的发现。

`dapm_set_mixer_path_status()`（`soc-dapm.c:402`）在**加 route 时**决定 `path->connect`：

```c
unsigned int val = dapm_read(p->sink->dapm, reg);   /* reg = mc->reg = 120 */
val = (val >> shift) & mask;
p->connect = !!val;
```

它把 `mc->reg` 当成 **codec 寄存器地址**去读。而 q6routing 的 `reg` 是 BE id，读到的当然不是"开关值"：

`q6routing.c:1106`

```c
static unsigned int q6routing_reg_read(...) { return 0; }   /* 恒 0 */
```

于是 `val = (0 >> 0) & 1 = 0` → **所有 q6routing mixer path 的初始 `connect` 都是 0**。【源码】

这解释了三件事：

- 没有 `Failed to add route`（route 加成功了，path 存在）；
- debugfs 里 mixer 看不到任何 `in`（见 1.6）；
- playback 侧同样看不到 control 子 widget（RX mixer 也是同一套机制）。

### 1.6 修正 v74 的一个误判

`dapm_widget_power_read_file()`（`soc-dapm.c:2449`）输出 path 时：

```c
if (!p->connect)
	continue;        /* 断开的 path 直接不打印 */
```

**debugfs 只显示 `connect == 1` 的 path。** 所以 v74 里"`MultiMedia1 Mixer` 输入端完全为空"
应读作"**所有输入 path 都存在但都处于断开状态**"，不是"path 没有建立"。
v74 报告里"断点定位"的结论方向对（确实断在这里），但物理解释错了。

### 1.7 初始化顺序

| 顺序 | 位置 | 动作 |
|---|---|---|
| 1 | `soc-core.c:1518`（`soc_probe_component`）| 加组件 routes（`intercon[]`，含 `{mix,"TX_CODEC_DMA_TX_3","TX_CODEC_DMA_TX_3"}`），此时 `connect` 被算成 0 |
| 2 | `soc-core.c:2094` | `snd_soc_dapm_link_dai_widgets()` |
| 3 | `soc-core.c:2102/2107` | 加 card 级 routes |
| 4 | `soc-core.c:2164` | `snd_soc_dapm_new_widgets()` → `dapm_new_mixer()` 创建 kcontrol 并 `dapm_kcontrol_add_path()` |

**kcontrol 在 route 之后才创建**，所以加 route 时不可能从 kcontrol 读初值——只能用 1.5 那条寄存器路径。这是结构性的，不是本次移植引入的。

### 1.8 control 是否被多个 FE/BE 共用

`dapm_is_shared_kcontrol()`（`soc-dapm.c:1142`）比较的是**指针**
`&w->kcontrol_news[i] == kcontrol_new`。

q6routing 里每个 mixer widget 持有各自的数组（`mmul1_mixer_controls` … `mmul8_mixer_controls`，
以及 48 个 RX 数组），**没有指针复用 → 不存在跨 widget 共享**。【源码 + 设备实测：8 个独立 numid】

反过来，每个 widget 内部有 48 个控件（每个 BE 一个），但它们共享**同一个 `session->port_id` 槽位**，
所以同一个 FE 同时只能连一个 BE。

### 1.9 一个必须记录下来的隐患

**session 索引的两套语义不一致：**

| 位置 | 索引 | 含义 |
|---|---|---|
| `msm_routing_get/put_audio_mixer` | `mc->shift` | FE 序号（MM1=0）|
| `q6routing_stream_open()`（`q6routing.c:377`）| `stream_id - 1` | ASM 会话号 − 1 |

两者只在"MM1 且 ASM 会话号为 1"时重合。本轮能对上是因为我们开的正是 `MultiMedia1`。
若换 MM2 或 ASM 会话号漂移，`port_id` 会读错槽位，表现为 hw_params 报
`Routing not setup for MultiMedia%d Session`。【源码；本轮未验证错位场景】

---

## 2. 第二阶段：设备只读探测

工具 `tools/v74a/pcmctl.c`（纯 syscall，静态，6136 B，sha256 `0faf75b1…c809`），
直接 include 内核 uapi `<sound/asound.h>`，只用 `CARD_INFO` / `ELEM_LIST` / `ELEM_INFO` /
`ELEM_READ` / `ELEM_WRITE` 五个 ioctl。

**查找方式：先 `ELEM_LIST` 让内核回填全部 `snd_ctl_elem_id`，再按名字字符串精确匹配。全程不猜 numid。**
写入前强制校验：名字唯一、类型为整数/布尔、`count == 1`、值在 `[min,max]`、`access & WRITE`。

```
card=0 id=H2021M driver=sm8250
total_controls=1158
```

目标：

```
numid=708 iface=2 type=BOOLEAN count=1 access=3 min=0 max=1
value=0 name="MultiMedia1 Mixer TX_CODEC_DMA_TX_3"
```

- `iface=2` = `SNDRV_CTL_ELEM_IFACE_MIXER`
- `access=3` = READ | WRITE
- 类型是 **BOOLEAN** 而非 INTEGER：`snd_soc_info_volsw()` 在 `max - min == 1` 时报 BOOLEAN，取值范围仍是 0/1

同名控件全卡共 8 个（每个 FE 一个），名字唯一性成立：

```
numid=708  MultiMedia1 Mixer TX_CODEC_DMA_TX_3   val=0
numid=772  MultiMedia2 Mixer TX_CODEC_DMA_TX_3   val=0
numid=836  MultiMedia3 Mixer TX_CODEC_DMA_TX_3   val=0
numid=900  MultiMedia4 Mixer TX_CODEC_DMA_TX_3   val=0
numid=964  MultiMedia5 Mixer TX_CODEC_DMA_TX_3   val=0
numid=1028 MultiMedia6 Mixer TX_CODEC_DMA_TX_3   val=0
numid=1092 MultiMedia7 Mixer TX_CODEC_DMA_TX_3   val=0
numid=1156 MultiMedia8 Mixer TX_CODEC_DMA_TX_3   val=0
```

与 1.8 的源码结论一致：8 个独立控件，无一被共享。

---

## 3. 第三阶段：单变量实验

### 3.1 原始值

```
numid=708 old=0
```

### 3.2 写入

```
wrote=1 readback=1        （RC=0）
```

只写了这一个 control，其余 1157 个控件未触碰。

### 3.3 DAPM 前后差异

**写入前**（`MultiMedia1 Mixer`，`in 0`）：

```
MultiMedia1 Mixer: Off  in 0 out 0
 widget-type mixer
 out  "static" "MM_UL1" "…service@7:dais"
```

**写入后**：

```
MultiMedia1 Mixer: Off  in 0 out 0
 widget-type mixer
 out  "static" "MM_UL1" "…service@7:dais"
 in  "TX_CODEC_DMA_TX_3" "TX_CODEC_DMA_TX_3" "…service@4:dais"
```

整条链路现在是通的（四段全部为 `connect == 1`，否则不会打印）：

```
MultiMedia1 Capture (dai_out, service@7 q6asm)
  in  ← MM_UL1
MM_UL1 (aif_out, service@7)
  in  ← MultiMedia1 Mixer
MultiMedia1 Mixer (mixer, service@8 q6routing)
  in  ← "TX_CODEC_DMA_TX_3"   ← 本轮打开的这一条
  out → MM_UL1
TX_CODEC_DMA_TX_3 (aif_out, service@4 q6afe)
  out → "TX_CODEC_DMA_TX_3" "MultiMedia1 Mixer"    ← 对称的反向 path
  in  ← TX_CODEC_DMA_TX_3 Capture
```

`dapm_connect_path()` 会同时更新双向 path，所以 BE 侧出现反向 `out` 是正确现象。

### 3.4 dmesg 增量

写入本身**没有产生任何内核消息**（计数 694 → 696，两条都是无关的 `loop0: detected capacity change`）。
符合预期：put 成功路径静默，`snd_soc_dpcm_runtime_update()` 也不打印。

### 3.5 A/B 反证（同一 control，只改数值）

| 值 | `MultiMedia1 Mixer` 的 in path | PCM open |
|---|---|---|
| 0 | 无（只剩 `out MM_UL1`）| **-22** |
| 1 | `in "TX_CODEC_DMA_TX_3"` | **0** |

```
STEP1_SET0   numid=708 old=1 → wrote=0 readback=0
OPEN_WITH_0  open O_RDONLY failed: -22 / open O_RDWR failed: -22
STEP2_SET1   numid=708 old=0 → wrote=1 readback=1
OPEN_WITH_1  open ok with O_RDONLY
             HW_REFINE rc=0
```

同一个二进制、同一台设备、同一个进程路径，**唯一变量就是这个 control**。因果关系成立。

---

## 4. ADM routing 证据

### 4.1 源码：两条完全不同的路径

| 时机 | 函数 | 动作 |
|---|---|---|
| control put | `msm_routing_put_audio_mixer` | 只置 `session->port_id` + DAPM 重算。**不碰 ADM** |
| hw_params | `q6routing_stream_open()`（`q6routing.c:361`）| `q6adm_open()` + `q6adm_matrix_map()` |

`q6routing_stream_open()` 的唯一调用点：`q6asm-dai.c:273`（FE 的 `hw_params`）。

所以：**control 只负责"让 DAPM 图连通、让 FE 找到 BE"，真正把端口映射下发给 ADM 的是 hw_params。**

补充一点容易被忽略的：capture BE 的 DT 里 `platform` 就是 `&q6routing`

```dts
wcd-capture-dai-link {
	cpu      { sound-dai = <&q6afedai TX_CODEC_DMA_TX_3>; };
	codec    { sound-dai = <&wcd938x 1>, <&swr2 0>, <&txmacro 0>; };
	platform { sound-dai = <&q6routing>; };
};
```

所以 `routing_hw_params()`（`q6routing.c:1053`）会执行，`port_data[120]` 会被填入真实的
`path_type=ADM_PATH_LIVE_REC / sample_rate / channels / bits_per_sample`，不会出现"全 0 参数打开 ADM"。

### 4.2 观测：本轮**无法直接确认** ADM 收到映射

- 没有 `Routing not setup for MultiMedia%d Session`（`port_id < 0` 时的报错）→ `port_id` 已被本轮写入置为 120；
- 没有 `stream reg failed`（`q6asm-dai.c` 里 `q6routing_stream_open` 失败时的报错）；
- 但 q6adm 成功路径不打印任何东西，**没有任何日志能证明 `q6adm_matrix_map` 已下发**。

两种可能都自洽：要么 FE hw_params 先跑完、ADM 已映射，随后 BE 的 SoundWire 失败；要么在 BE 失败前 FE hw_params 尚未执行。
**本轮不改内核，无法区分，列为未解决项（见 §6.3）。**

---

## 5. 第四阶段：PCM open 结果

### 5.1 逐项

| 记录项 | 结果 |
|---|---|
| `open` 返回值 | **0**（control=1）/ **-22**（control=0）|
| 是否仍出现 `no backend DAIs enabled` | 不再出现（但见 5.3 的注意事项）|
| 是否进入 `hw_params` | **是**，返回 -22 |
| 是否触发 SoundWire 配置 | **是**，且失败 |
| 是否触发 AFE 配置 | 未观察到 AFE 时钟投票变化（`LPASS_HW_MACRO`/`LPASS_HW_DCODEC` 保持 4/4）|

### 5.2 hw_params 阶段的真实阻塞点

```
[1601.080662] qcom-soundwire 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
[1601.135612] qcom-soundwire 3210000.soundwire: swrm_wait_for_frame_gen_enabled: link status not disconnected
[1601.147662] qcom-soundwire 3210000.soundwire: link failed to connect
[1604.507195] qcom-soundwire 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
[1609.148422] qcom-soundwire 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
[1609.225194] qcom-soundwire 3210000.soundwire: swrm_wait_for_frame_gen_enabled: link status not disconnected
[1609.250453] qcom-soundwire 3210000.soundwire: link failed to connect
[1612.483045] qcom-soundwire 3230000.soundwire: swrm_wait_for_wr_fifo_avail err write overflow
```

master ↔ macro 对应关系（`sm8250.dtsi:2720/2767`）：

| master | 时钟源 | 本 capture BE 是否使用 |
|---|---|---|
| `swr1` = `3210000.soundwire` | `rxmacro@3200000` | 否 |
| `swr2` = `3230000.soundwire` | `txmacro@3220000` | **是**（`<&swr2 0>, <&txmacro 0>`）|

链路运行时状态（只读实测）：

```
sdw:2:0:0217:010d:00:4   UNATTACHED  suspended
sdw:3:0:0217:010d:00:3   UNATTACHED  suspended
3210000.soundwire        suspended
3230000.soundwire        suspended
```

`UNATTACHED` + `suspended` 是挂起态下的正常组合（开机时这两个 slave 是枚举成功并且 codec 绑定过的，见 v73a/v73b）。
真正的问题是**从挂起态恢复时 `swrm_wait_for_wr_fifo_avail` 等到写 FIFO 空位超时（write overflow）**——
FIFO 一直排不空，说明 master 的接口时钟没有真正跑起来，寄存器写根本没被发出去。

因此 v74-B 的课题不是"解码器错了"，而是"**SoundWire master 的 runtime resume 为什么没有把链路拉起来**"。

### 5.3 一个必须说清的判据问题

`no backend DAIs enabled` 用的是 `dev_err_once()`（`soc-pcm.c:2898`），**全生命周期只打印一次**。
本轮 dmesg 里那一条是**写入之前**那次失败留下的，不是新消息。

所以"现在不再报"不构成证据——真正的证据是 `open` 返回 0（5.1 / 3.5）。
v74-B 及以后请一律以返回值 + DAPM 状态为判据，不要用这条日志的有无。

### 5.4 关于 dapm_pop_time

`debugfs/asoc/dapm_pop_time` 是 `sound/soc/soc-dapm.c:43` 的 `static u32 pop_time`，
只用于 `dapm_pop_dbg()` / `dapm_pop_wait()` 的调试延时与日志开关，默认 0。

**它不是上电计数器**，值 0 只表示"pop 调试关闭"。判断是否上电要看每个 widget 的 `On/Off`
和 `bias_level`（本轮 `bias_level = Off`，因为 hw_params 失败、卡片从未进入 Prepare/On）。

---

## 6. 未解决问题

### 6.1 SoundWire master resume 失败（下一层真正阻塞点）

`swrm_wait_for_wr_fifo_avail` 超时，写命令发不出去。候选方向（均未验证）：
master 恢复时的时钟使能顺序、`rxmacro`/`txmacro` 的 runtime PM、以及链路重新枚举（bank/DP0）的时序。

### 6.2 为什么 `swr1`（playback master）也在报错

capture BE 只用 `swr2`，但 `3210000.soundwire` 同样报了 `link failed to connect`。
可能是 codec 组件上电时同时触碰了两个 slave，也可能是两个 master 共用一次 resume 流程。
**未定性。** 这会影响 v74-B 的定位范围，需要先查清。

### 6.3 ADM 是否收到映射

见 §4.2。需要 trace 或一次性打印才能确认，属于"要改内核"的范畴，本轮按指令不做。

### 6.4 `hw_params` 的 -22 具体出自哪个 DAI

已确认是 SoundWire 段，但没定位到底是 `swr2` 的 `.hw_params`、`txmacro`，还是 `wcd938x` 的
`wcd938x_sdw_hw_params` 先返回错误。v74-B 应先把这段的返回路径拆开。

### 6.5 仍未触及的两个旧疑点

- `SDW Pin0`（播放方向 DAI）挂在 capture BE 里的方向问题；
- `be_hw_params_fixup` 强制 4 声道与 codec/AFE 的兼容性。

两者都要 hw_params 真正通过才会暴露。

### 6.6 session 索引不一致（§1.9）

本轮恰好走 MM1 才成立。任何换 FE 的测试都要重新核对，否则会误判为"驱动坏了"。

---

## 7. 修改记录与恢复方法

### 7.1 本次唯一改动

| 对象 | 原值 | 现值 | 位置 |
|---|---|---|---|
| ALSA control `MultiMedia1 Mixer TX_CODEC_DMA_TX_3`（numid 708）| **0** | **1** | 设备运行时状态，非持久化 |

- 没有改内核源码、没有改 DTB、没有刷任何镜像、没有新增/卸载模块。
- 重启即恢复默认（默认 0，因为 `q6routing_reg_read()` 恒 0 → `path->connect = 0`）。

### 7.2 恢复原值

```sh
/tmp/pcmctl set "MultiMedia1 Mixer TX_CODEC_DMA_TX_3" 0
```

已实测有效（§3.5 STEP1_SET0：`old=1 → wrote=0 readback=0`，DAPM in path 随即消失）。

### 7.3 需要保留现场时

保持为 1 即可，DAPM 图会一直连通，不影响其他功能（path 上电仍取决于是否开流）。

### 7.4 回滚整机

本轮未改任何持久化内容，**无需回滚**。若要从 v73b 退回，仍按旧流程刷 recovery 一个分区。

---

## 8. 复现步骤

```sh
# 1. 探测（只读）
/tmp/pcmctl card
/tmp/pcmctl list "MultiMedia1 Mixer"
/tmp/pcmctl get  "MultiMedia1 Mixer TX_CODEC_DMA_TX_3"

# 2. 基线
P="/sys/kernel/debug/asoc/Huawei MatePad Pro 10.8 2021 (MRR-W29)"
cat "$P/17300000.remoteproc:glink-edge:apr:service@8:routing/dapm/MultiMedia1 Mixer"

# 3. 单变量写入
/tmp/pcmctl set "MultiMedia1 Mixer TX_CODEC_DMA_TX_3" 1

# 4. 验证 path
cat "$P/17300000.remoteproc:glink-edge:apr:service@8:routing/dapm/MultiMedia1 Mixer"

# 5. PCM open
/tmp/pcmcap probe
```

---

## 9. 产物清单

| 文件 | 大小 | sha256 |
|---|---|---|
| `tools/v74a/pcmctl.c` | — | `d614d0b2600fe085a365795d08621a932147459fb718cd669b7f75a7e72d3f19` |
| `tools/v74a/pcmctl` | 6136 B | `0faf75b1ce88a1e912f58569031a00f4ac4f09ef35c9ce683005e7235d73c809` |
| `logs/v74a-serial/v74a-dmesg.log` | 54,369 B / 708 行 | `5fa8127eeac08ca0927c7da1cabe10a4c1e97f7b5fb83ed9ed9373da56df9076` |
| `logs/v74a-serial/v74a-ctl.txt` | 1,145 B | `556137089cb8bf592c45ff52dedbece0a137d11e072da3802b78fbd263150574` |
| `logs/v74a-serial/v74a-dapm.txt` | 1,332 B | `b13240ee92813af41c0807bf4c5549b5f6bb8900401f1cdc1b46d7b134688929` |

设备上保留：`/tmp/pcmctl`、`/tmp/pcmcap`、`/tmp/pcmctl.b64`、`/tmp/v74a*.{txt,log,tgz,b64}`（内存盘，重启即失）。
