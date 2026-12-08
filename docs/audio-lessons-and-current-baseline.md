# MRR-W29 音频移植经验与当前基线

这份记录用于后续迭代，避免重复走已经验证失败的路径。

## 已确认的稳定基线

- v38 的 Linux 桌面、触控和 userdata fallback 可用。
- GPU 拖影已明显减轻，当前方案应保留。
- UEFI/boot 稳定哈希：`9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a`。
- 当前 v57 刷写后仍能进入 Linux，串口 COM27 可用，userdata 未被格式化。

## 已排除的错误方向

1. 通用 `qcom,sm8250-sndcard` 不适合 MRR-W29 的音频拓扑。
2. 把 Q6/AFE/SoundWire 依赖拆成多个模块会造成 `Unknown symbol` 或加载顺序问题。
3. 用兼容补丁吞掉 AFE/SoundWire 超时，会掩盖真正的板级资源错误。
4. DBY-W09 的 TFA9874 功放节点不能直接套到 MRR-W29；本机实测是四颗 AW88262，且需要独立驱动与校准。
5. 音频失败不是当前启动卡住、GPU 拖影或 userdata fallback 的原因；v57 已证明这些路径可以独立工作。

## v57 真机结果

- 复合模块 `snd_soc_mrr_kona` 成功加载，没有 `Unknown symbol`。
- 仍然没有 ALSA 声卡，失败日志为：
  - `qcom-q6afe ... AFE failed to vote (3)`；
  - `va_macro 3370000.codec ... error -110`；
  - RX/TX SoundWire 因 `rx-swr-active-state`/`tx-swr-active-state` 供应者未就绪而 deferred probe；
  - 音频 I2C 控制器缺 `qup-core` ICC path。

## 下一步只允许改动的范围

- 补齐 `rx_swr_active`/`tx_swr_active` pinctrl 状态及 SoundWire 宏的供电/时钟依赖；
- 给 MRR 音频 I2C 节点补正确的 `interconnects` 和 `interconnect-names`；
- 对照 SM8250 主线和华为开源 DTS 核对 VA macro 的 supply/clock/reset；
- 保持 capture-only 拓扑，暂不启用 AW88262 播放链路。

每次只生成一个新 DTB，先通过串口读取 deferred-probe、AFE、SoundWire 和 `/proc/asound`，确认有声卡后才处理功放。

## 2026-11-15 新增教训（v69 失败）

6. **不要在 `q6afe_probe()` 里直接调用 `q6core_is_adsp_ready()`。** 该函数的重试循环
   （`sound/soc/qcom/qdsp6/q6core.c:301-321`）在 `apr_send_pkt()` 快速失败时没有任何
   `msleep()`/`cond_resched()`，会变成每次 3 秒的硬空转，且在 `g_core->lock` 下、
   随每次 deferred probe 重试重复发生。v69a/v69b 因此启动约 21.5 秒时 RCU stall
   （`RCU GP kthread starved`），进不了 shell。
7. **不要用"音频内核 + 禁音频 DT"做稳定性对照。** v60 时代和 v69a 都证明这个组合必现
   早期 stall，测出来的是已知规律，不能用来判断内核改动是否有害。
8. 判断内核改动好坏，必须和"能启动的完整组合"对比（v57 内核 + v57 原始 DTB 二进制），
   并且**先接串口再刷机**——v69a/v69b 两轮都只有屏幕照片，没有 panic 栈，取证成本很高。

### v69 之后的下一步约束

- 0013 只剩"应答处理"这半部分可用（0x100f4/0x100f6/0x100f5 分支、`client_handle` 解析），
  已在 `patches/deprecated/0013-q6afe-adsp-ready-vote.FAILED.patch` 存档；
- readiness 不能再靠 probe 内轮询：改为由 ADSP remoteproc 运行状态或 q6core 状态回调驱动，
  或使用带 `msleep()`、预算很短的让步式循环；
- 下一候选只改一处，且必须先在 v61 上确认设备能正常停下，再刷候选。
