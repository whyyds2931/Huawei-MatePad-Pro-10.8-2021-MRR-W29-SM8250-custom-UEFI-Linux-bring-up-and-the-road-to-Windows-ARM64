# v73b 真机结果：声卡立起来了

日期：2026-11-16 23:07
镜像：`out/dualboot-mrr-w29-v73b/`（recovery `4a92cc26…`，已刷，vbmeta `fa71290a…`）
内核：`#35 SMP PREEMPT Mon Nov 16 23:00:16 CST 2026`
日志：`logs/v73b-dmesg.log`（646 行 / 50,094 B / sha256 `3afb7f70…4d1b`）

---

## 0. 结论

**四层验收全过。这是整个项目第一次在这台机器上出现声卡。**

```
0 [H2021M]: sm8250 - Huawei MatePad Pro 10.8 2021 (M
             Huawei MatePad Pro 10.8 2021 (MRR-W29)
```

审计报告预判的两个失败点（`wcd938x_soc_codec_probe` 首次执行、`wcd_mbhc_start`）**都没有发生**。同时 v73a 遗留的 4 条 `idr_alloc failed` 与 4 条 `Failed to add apr svc` 一并消失。

---

## 1. 分层验收

| 层 | 判据 | 实测 | 结论 |
|---|---|---|---|
| L0 | 进 shell、无 RCU stall | `uname -r` = `7.2.0-g9814fb2a88ea-dirty`，串口正常 | ✅ |
| L1 | machine probe 到末尾 | 【设备】`1.041488 snd-mrr-kona sound: MRR Kona machine: four-slot TDM at 6144000 Hz` | ✅ |
| L2 | 卡注册 | 【设备】`/proc/asound/cards` → `0 [H2021M]: sm8250 - Huawei MatePad Pro 10.8 2021 (MRR-W29)` | ✅ |
| L3 | 链路成型 | 【设备】`/proc/asound/pcm` 三条：`00-00 MultiMedia1 / 00-01 MultiMedia2 / 00-02 MultiMedia3`，各 `playback 1 : capture 1` | ✅（见 §2 修正） |
| L4 | BE codec 绑定 | 【设备】卡 debugfs 下同时有 `audio-codec`、`3230000.soundwire`、`3220000.txmacro`、`service@4:dais`、`service@8:routing`；`audio-codec/dapm/` 内含 `WCD AIF1 Capture` | ✅ |

`card->id` 显示 `H2021M`、`driver` 显示 `sm8250` 都符合驱动设计：`card->name` 由 DT `model` 解析（`common.c:32`），`card->driver_name` 来自 `of_device_get_match_data()` → 第 6 条 compatible 的 `.data = "sm8250"`。

---

## 2. 修正审计 §10 的 L3 判据（原判据是错的）

审计原文要求"debugfs/asoc/<card>/ 下有 **4 条 pcm**（`MultiMedia1/2/3`、`WCD Capture`）"。

【源码】`WCD Capture` 是 `no_pcm=1` 的 BE（`common.c:140-142`），**BE 从不注册 pcm 设备**，所以：

- `/proc/asound/pcm` 只有 3 条是**正确**结果，不是少了一条；
- 卡 debugfs 下那 10 个目录是**每个 component 的 DAPM context**，不是 link 列表；`WCD Capture` 不会以 link 名出现。

正确的 L3 应表述为：**3 条 FE pcm + BE 的 5 个参与组件全部出现在卡的 DAPM context 里**。这条已按实测改写，v74 及以后都用新判据。

---

## 3. 干净度：v73a → v73b 全量 dmesg 差异

去掉时间戳后做集合比对（`v73a-dmesg.log` 654 行 vs `v73b` 646 行）。

### 3.1 消失的（v73a 有、v73b 无）

```
No soundcards found.
qrtr-smd: HELLO 1/1 done, rc=0
qrtr: HELLO enqueue node=5 … len=20
qrtr: HELLO xmit returned 0
qrtr: RX len=52 type=4 ×9              ← HELLO 回包
qrtr: RX new-server … ×8               ← DSP 重播全部服务
qcom,apr …: Failed to add apr 3 svc    ← 二次注册
qcom,apr …: Failed to add apr 4 svc
qcom,apr …: Failed to add apr 7 svc
qcom,apr …: Failed to add apr 8 svc
qcom,apr …: idr_alloc failed: -28 ×4
```

**这里有一个对 v73a 结论的修正**：v73a 报告把这 4 条 `idr_alloc failed` 记作"ENOSPC 噪声"，实际上同一时段还有 4 条 `Failed to add apr 3/4/7/8 svc`——**第二次 APR 服务注册是真的失败了**，不只是 idr 分配失败。功能上无影响（第一次注册已成功，组件全在），但这说明审计 §7.5 的因果链不仅成立，而且比记录的更严重。停掉 HELLO 后整条链路彻底消失。

### 3.2 新增的（v73b 有、v73a 无）

```
snd-mrr-kona sound: MRR Kona machine: four-slot TDM at 6144000 Hz
  #0: Huawei MatePad Pro 10.8 2021 (MRR-W29)
input: Huawei MatePad Pro 10.8 2021 (M Headset Jack as /devices/platform/sound/sound/card0/input2
```

第三条是**意外的好消息**：`qcom_snd_wcd_jack_setup()` → `wcd_mbhc_start()` 成功，MBHC 注册了 jack input 设备。审计 §8.2 列为"中概率"的第二个失败点（`Failed to set jack: %d`）也没发生。

其余新增行都是启动期通用打印（内核版本号、内存汇总、`sync_state() pending`、`loop0` 容量变化），随构建号/时序变化，无功能含义。

---

## 4. 关键时序

```
0.932531  PDR: handle allocated, locator lookup queued
0.932566  PDR: lookup added service='avs/audio'
0.932828  PDR: locator announced node=1 port=16385
0.948733  PDR: Indication … state: 0x1fffffff          ← PD UP
0.950085  Adding APR/GPR dev: aprsvc:service:4:3
0.950506  Adding APR/GPR dev: aprsvc:service:4:4
0.974276  Adding APR/GPR dev: aprsvc:service:4:7
0.982012  Adding APR/GPR dev: aprsvc:service:4:8        ← 恰好 4 条，无重复
0.988543  qrtr-smd: xmit len=64 rc=0                    ← 唯一一次 QRTR 发送，不是 HELLO
1.029377  rx_macro: Unsorted reg_defaults（已知无害）
1.034848  qcom-soundwire 3210000: din-ports mismatch（已知无害）
1.037974  qcom-soundwire 3230000: din-ports mismatch（已知无害）
1.038791  wcd938x_codec: bound sdw:2:0:0217:010d:00:4
1.038811  wcd938x_codec: bound sdw:3:0:0217:010d:00:3
1.041488  snd-mrr-kona: MRR Kona machine: four-slot TDM at 6144000 Hz   ← 卡 probe
```

`wcd938x_codec` 的 1.0387 是 **SoundWire slave probe**（组件注册），`wcd938x_soc_codec_probe` 紧随其后的卡 bind 阶段执行——卡能注册成功，即证明组件 `.probe` 全部返回 0。

干净度三项（审计 §10）：

| 指标 | v73a | v73b |
|---|---|---|
| `qrtr: HELLO` | 1 | **0** ✅ |
| `idr_alloc failed` | 4 | **0** ✅ |
| `Adding APR/GPR dev` | 8 | **4** ✅ |

---

## 5. 保持住的既有成果

| 项 | 状态 |
|---|---|
| PDR 五环 | 【设备】全通，UP 在 0.948733 |
| APR 4 个服务 | 【设备】4:3 / 4:4 / 4:7 / 4:8，各一条 |
| AFE vote | 【设备】`LPASS_HW_MACRO` prepare=4 enable=4、`LPASS_HW_DCODEC` prepare=4 enable=4，零失败，与 v73a 一致 |
| ASoC 组件 | 【设备】`debugfs/asoc/components` 11 行，与 v73a 完全相同 |
| deferred | 【设备】只剩 3 条 `geni_i2c qup-core ICC`（与音频无关的老问题） |
| SoundWire / macro | 【设备】3210000/3230000/3200000/3220000/3370000 全部不在 deferred |

---

## 6. 仍未验证的（v74 的事）

1. **能不能开流**。v73b 只做到"卡存在"，`dapm_pop_time = 0` 说明 DAPM 图从未被上电过一次。`aplay` 一个 wav 才会真正触发 `hw_params` → AFE port 配置 → SoundWire 传输。
2. **`SDW Pin0` 方向疑点**（审计 §5.3）：它是 playback DAI，却出现在 capture 的 BE 里。方向改由 DAPM 推导而不是 `dpcm_playback/dpcm_capture` 字段，这条在开流时才会暴露。
3. **`be_hw_params_fixup` 的 4 声道假设**：`TX_CODEC_DMA_TX_3` 分支把 channels 强制为 4，与 `wcd938x-sdw-tx` 的 1–4ch 能力一致，但没跑过真实 hw_params。
4. 录音侧还需 `rxmacro`/`va_macro`（3370000）参与，本轮未触及。

---

## 7. 回滚

| 目标 | 目录 | recovery sha256 |
|---|---|---|
| v73a | `out/dualboot-mrr-w29-v73a/` | `dec81d35…119f` |
| v72b | `out/dualboot-mrr-w29-v72b/` | `9656e857…3560` |
| v61（稳定基线） | `out/dualboot-mrr-w29-v61/` | `8f90b669…1eb0` |

vbmeta 三者同一份 `fa71290a…0d58`，回滚只刷 recovery 一个分区。

---

## 8. 采集方式与产物

串口 `COM27`，`console=tty0 loglevel=4` 所以 `pr_info` 不进串口，必须先落盘：

```sh
cd /tmp
dmesg > v73b-dmesg.log
cat /proc/asound/cards > v73b-cards.txt
cat /proc/asound/pcm   > v73b-pcm.txt
ls -l /sys/kernel/debug/asoc/ > v73b-asoc.txt
ls -l /sys/kernel/debug/asoc/Huawei*/ >> v73b-asoc.txt
cat /sys/kernel/debug/devices_deferred > v73b-deferred.txt
cat /sys/kernel/debug/asoc/components > v73b-components.txt
tar czf v73b.tgz v73b-*.{log,txt}
base64 -w0 v73b.tgz > v73b.b64      # 16228 B，19 个 900B 分块
```

`scripts/serial-pull-b64.ps1` 分块拉回，传输 sha256 `a198193c…6937`，落地解包 6 个文件，dmesg 内容 sha256 `3afb7f70…4d1b`。

存档：`logs/v73b-serial/`（原始 6 文件）、`logs/v73b-dmesg.log`、`logs/v73b-serial.tgz`。
