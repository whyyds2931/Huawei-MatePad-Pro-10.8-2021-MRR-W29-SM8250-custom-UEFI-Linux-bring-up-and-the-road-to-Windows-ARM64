# v74 首次开流结果：卡在 DPCM 的 BE 发现阶段

日期：2026-11-16 23:20
环境：设备仍在 v73b（`#35`，recovery `4a92cc26…`），**未重新构建、未刷机、未改任何内核源码或 DTS**
工具：`tools/v74/pcm-cap-raw.c`（纯 syscall 静态二进制，3960 B，sha256 `a27825d3…1280`）

---

## 0. 结论

| 层 | 目标 | 结果 |
|---|---|---|
| L1 | PCM 能力检查 | ✅ 设备节点齐全，3 条 FE，各 playback 1 + capture 1 |
| L2 | 打开 PCM / hw_params | ❌ **`open()` 返回 -EINVAL**，未到 hw_params |
| L3 | 短时录音 | 未执行 |
| L4 | 录音数据检查 | 未执行 |

**阻塞点比预想更早**：不是 SoundWire、不是 AFE DMA、不是 DSP、不是 Codec——是 ASoC **DPCM 在 FE 打开时找不到可达的 BE**。

```
[545.130872] MultiMedia1: ASoC: no backend DAIs enabled for MultiMedia1,
             possibly missing ALSA mixer-based routing or UCM profile
```

这是整份 dmesg 里**唯一**一条 `ASoC:` 消息。

---

## 1. 为什么需要一个自制工具（环境约束，先记账）

| 事实 | 证据 |
|---|---|
| 设备 rootfs 是 Alpine/musl，137 个 busybox applet | 【设备】`ls /usr/bin \| wc -l` |
| **没有 arecord / aplay / tinymix / amixer** | 【设备】`command -v` 四个全 `NO-` |
| **没有 libasound** | 【设备】`ls /usr/lib/libasound*` → No such file |
| **没有任何网络接口**（只有 `lo`） | 【设备】`ip addr show` |
| 有 apk 仓库配置但无 `/etc/resolv.conf` | 【设备】`cat /etc/apk/repositories` |

所以 `apk add alsa-utils` 这条路断死。只能自己写一个直接走 ioctl ABI 的二进制。

`tools/v74/pcm-cap-raw.c`：
- `-nostdlib -static -ffreestanding -fno-builtin`，只有 `openat/ioctl/read/write/clock_gettime/close/exit` 七个 syscall
- 直接 include 内核 uapi 的 `<sound/asound.h>`，`struct snd_pcm_hw_params` 布局不是手抄的
- 入口用顶层 asm 定义（GCC 在 aarch64 上忽略 `__attribute__((naked))`）
- 编译后 3960 B，base64 后 5280 字符，串口 7 个 800B 分块传完
- 新增 `scripts/serial-push-b64.ps1`（此前只有拉取方向）

传输校验：设备端 `sha256sum /tmp/pcmcap` = 本地 `a27825d3…1280` ✅

---

## 2. L1：PCM 能力

【设备】
```
/dev/snd/  controlC0 pcmC0D0p pcmC0D0c pcmC0D1p pcmC0D1c pcmC0D2p pcmC0D2c timer
/proc/asound/pcm
00-00: MultiMedia1 (*) :  : playback 1 : capture 1
00-01: MultiMedia2 (*) :  : playback 1 : capture 1
00-02: MultiMedia3 (*) :  : playback 1 : capture 1
```

`HW_REFINE` 没能跑到——因为 `open()` 就先失败了，所以 format/rate/channels 的实际支持范围**还没有拿到**。这一项等 open 通了补。

> 顺带修正一个我在工具里犯的错并已修掉：capture-only 的 PCM 不能拿 `O_RDWR` 开，必须先试 `O_RDONLY`；`-EINVAL` 一开始被我误判成打开模式问题。

---

## 3. L2：open 失败，以及内核真正说的话

【设备】
```
open O_RDONLY failed: -22
open O_RDWR  failed: -22
dd: can't open '/dev/snd/pcmC0D0c': Invalid argument
```

`busybox dd` 得到同样的 `Invalid argument` → **不是我的 syscall 写错**，是内核拒绝。

`-EINVAL` 在 `snd_pcm_open()` 里的来源只有三处【源码 `sound/core/pcm_native.c:2806-2853`】：`snd_pcm_attach_substream()`、`snd_pcm_hw_constraints_init()`、`substream->ops->open()`。第三条就是 ASoC 的 `soc_pcm_open()`，而它给出的正是那句 `no backend DAIs enabled`。

---

## 4. DAPM 图实测：断点精确定位在 `MultiMedia1 Mixer` 的入口

【设备】以下都是 `cat /sys/kernel/debug/asoc/<card>/<component>/dapm/<widget>` 的原文。

FE 侧（q6asm，`service@7:dais`）：
```
MM_UL1: Off in 0 out 0
 stream MultiMedia1 Capture inactive
 widget-type aif_out
 out  "static" "MultiMedia1 Capture" "…service@7:dais"
 in   "static" "MultiMedia1 Mixer"   "…service@8:routing"

MultiMedia1 Capture: Off in 0 out 0
 widget-type dai_out
 in   "static" "MM_UL1" "…service@7:dais"
```

BE 侧（q6afe，`service@4:dais`）：
```
TX_CODEC_DMA_TX_3: Off in 0 out 0
 widget-type aif_out
 in   "static" "TX_CODEC_DMA_TX_3 Capture" "…service@4:dais"
```

中间（q6routing，`service@8:routing`）：
```
MultiMedia1 Mixer: Off in 0 out 0
 widget-type mixer
 out  "static" "MM_UL1" "…service@7:dais"
        ← 没有任何 in
```

**链路：`MultiMedia1 Capture` ← `MM_UL1` ← `MultiMedia1 Mixer` ← ∅**

三段都通，唯独 `MultiMedia1 Mixer` 的**输入侧为空**。`TX_CODEC_DMA_TX_3` 到不了 mixer，DPCM 从 FE 沿 inputs 走三步就断了 → 0 条 BE 路径 → `-EINVAL`。

---

## 5. 静态定义是齐全的，问题在"没生效"

【源码 `sound/soc/qcom/qdsp6/q6routing.c`】

| 位置 | 内容 |
|---|---|
| 128 行 | `Q6ROUTING_TX_DAPM_ROUTE` 宏里**有** `{ mix_name, "TX_CODEC_DMA_TX_3", "TX_CODEC_DMA_TX_3" }` |
| 316 行 | `Q6ROUTING_TX_MIXERS` 宏里**有** `SOC_SINGLE_EXT("TX_CODEC_DMA_TX_3", …)` |
| 942 行 | `MultiMedia1 Mixer` 的 kcontrols = `mmul1_mixer_controls` = `Q6ROUTING_TX_MIXERS(MM1)` |
| 1043 行 | `{"MM_UL1", NULL, "MultiMedia1 Mixer"}`（这条无 control，所以建成了） |

命名完全对得上，route 的 sink/control/source 三者在 DAPM 里都存在。而且：

- `snd_soc_dapm_add_route()` 失败会 `dev_err("ASoC: Failed to add route …")`【源码 `soc-dapm.c`】
- 设备上 `dmesg | grep -c "ASoC:"` = **1**，就是那条 "no backend DAIs enabled"
- ⇒ **所有 route 都没有报错**

顺序也正确【源码 `soc-core.c`】：2102 行加 component routes → 2107 行加 DT `audio-routing` → 2164 行 `snd_soc_dapm_new_widgets()`。

---

## 6. 一个覆盖全卡的观察：所有 mixer 都没有 control 子 widget

【设备】q6routing 的 `dapm/` 目录共 **74** 个 widget，全部是 mixer 本身：

```
ls … /dapm/ | grep "PRI_MI2S_RX Audio Mixer"     → 只有 1 条（mixer 自己）
ls … /dapm/ | grep "PRIMARY_TDM_RX_0 Audio Mixer" → 只有 1 条（mixer 自己）
ls … /dapm/ | grep "MultiMedia1"                  → 只有 "MultiMedia1 Mixer"
```

按旧版 ASoC 的行为，每个 `SND_SOC_DAPM_MIXER` 的每个 kcontrol 都应生成一个 `"<mixer> <control>"` 子 widget。这里**一个都没有**，而且 playback 侧（`PRI_MI2S_RX Audio Mixer`）同样没有。

**⇒ 这不是 capture 专属缺陷，也不是我们驱动的问题。**

【源码】`dapm_new_mixer()` 在本树里的逻辑与旧版相反：

```c
for (i = 0; i < w->num_kcontrols; i++) {
    snd_soc_dapm_widget_for_each_source_path(w, path) {   /* 只遍历已存在的 path */
        if (path->name != (char *)w->kcontrol_news[i].name)
            continue;
        if (!w->kcontrols[i])
            dapm_create_or_share_kcontrol(w, i);
```

它**只为已经存在的 source path 创建 kcontrol**，而 path 的建立又依赖 `dapm_connect_mixer()` 先在 `w->kcontrol_news` 里按名字找到 control 并把 `path->name` 设好。两条链路的先后依赖，在本树里没有闭合——结果是 mixer 的 `sources` 一直是空的。

【推测】这是 7.2.0 这棵树里的 ASoC DAPM mixer 初始化顺序问题，与 qcom 驱动无关。要确认需要对照上游同版本提交。

---

## 7. 用户提的三个风险点，现在各自的状态

| 风险 | 状态 |
|---|---|
| `SDW Pin0` 方向对不对 | **尚未触及**。open 就失败了，DAI 还没被 hw_params/prepare 调用 |
| `be_hw_params_fixup` 强制 4 声道是否兼容 | **尚未触及**。连 hw_params 都没进 |
| DAPM 上电（PRE_PMU/POST_PMU） | **尚未发生**。`dapm_pop_time` 仍是 0；但注意它的语义是"pop 抑制延迟"，不是上电计数器，不能当作未上电的证据——真正的证据是每个 widget 的 `Off in 0 out 0` |

结论：**v74 的阻塞层比预期早一层**——在 DPCM 的 BE 发现阶段，还没到 DAPM 上电、更没到 SoundWire/AFE 数据通路。之前 v73b 关于"静态拓扑已建立"的判断不受影响，静态节点确实都在（§4 的 widget 全部存在）；缺的是 **mixer 这条动态连接**。

---

## 8. 两条候选路线（需你定）

### A. 先用 kcontrol 打开 ADM map（不改内核）
写一个同类小工具，通过 `/dev/snd/controlC0` 的 `SNDRV_CTL_IOCTL_ELEM_WRITE` 把 `MultiMedia1 Mixer` 的 `TX_CODEC_DMA_TX_3` 置 1，观察 DAPM 是否因此建立 path、open 是否恢复。

- 优点：**零内核改动**，完全符合"先让日志说话"；而且 q6routing 的 `put` 回调会把 FE→BE 映射真的下发给 ADM（DSP），这是正常开流路径必需的一步
- 缺点：若 §6 的顺序问题成立，置 1 也不会生成 path，那就证伪了"纯 kcontrol 可解"

### B. 在 machine driver 加一条静态 route（改 1 处、1 行）
```c
{"MultiMedia1 Capture", NULL, "TX_CODEC_DMA_TX_3"}
```
绕开 mixer kcontrol，直接静态连通 FE 与 BE。

- 优点：最小改动、可秒回滚，能立刻验证"只要 DAPM 通了，后面 hw_params/AFE/SoundWire 会走到哪一步"
- 缺点：**绕过 ADM routing**，DSP 侧没有 FE→BE 的端口映射，很可能出现"能开流但读不到数据"；而且违反"先不改驱动"的原则

**我的建议：先 A 后 B。** A 的信息量最大且不污染代码；只有 A 失败才说明确实是 §6 那个 DAPM 顺序问题，那时 B 作为诊断手段也只会得到"假通"。

无论选哪条，**都不要同时动 SoundWire / WCD938x / AFE / DTS**——当前证据完全没指向它们。

---

## 9. 复现命令

```sh
# 设备上（工具已就位 /tmp/pcmcap）
/tmp/pcmcap probe        # 只 open + HW_REFINE
/tmp/pcmcap              # 全套：hw_params + 2 秒 capture
/tmp/pcmcap cap 1        # 录 1 秒
```

```sh
# DAPM 断点证据
P="/sys/kernel/debug/asoc/Huawei MatePad Pro 10.8 2021 (MRR-W29)"
cat "$P/17300000.remoteproc:glink-edge:apr:service@8:routing/dapm/MultiMedia1 Mixer"
cat "$P/17300000.remoteproc:glink-edge:apr:service@7:dais/dapm/MM_UL1"
cat "$P/17300000.remoteproc:glink-edge:apr:service@4:dais/dapm/TX_CODEC_DMA_TX_3"
ls  "$P/17300000.remoteproc:glink-edge:apr:service@8:routing/dapm/" | wc -l   # 74
dmesg | grep "ASoC:"                                                        # 只有 1 条
```

工具重建：
```sh
aarch64-linux-gnu-gcc -nostdlib -static -Os -ffreestanding -fno-builtin \
  -o pcm-cap-raw pcm-cap-raw.c -I/usr/aarch64-linux-gnu/include -Wl,-e,_start
aarch64-linux-gnu-strip pcm-cap-raw     # → 3960 B
```
推送：`scripts/serial-push-b64.ps1 -File <bin> -Remote /tmp/pcmcap.b64 -Chunk 800`
