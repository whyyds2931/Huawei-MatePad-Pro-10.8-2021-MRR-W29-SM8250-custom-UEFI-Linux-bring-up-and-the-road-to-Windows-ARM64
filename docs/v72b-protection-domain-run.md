# v72b：保护域实验（已构建、已刷机、已验证）

日期：2026-11-16 21:40（构建）／22:05（刷机）
前置：`docs/v72a1b-audit.md`（构建前的三项审计）
**实测结果见 `docs/v72b-boot-result.md`**：PDR 五环全通、audio_pd 报 UP、H4 被推翻，
当前唯一阻塞是 machine driver（`huawei,mrr-kona-snd`）缺失。

> 本文的判读表是**刷机前**写下的，其中一条已被实测证伪：
> "1.1 s 处仍有 `Adding APR/GPR dev` = 属性没读到"是**错的**——
> PD UP 本身就在 1.127754 到达，注册紧跟其后。判据要看二者**先后**，不看绝对时间。
> 下表已就地更正，勿再引用旧版。

---

## 1. 本版相对 v72a1b 的唯一功能变量

```
DTB : out/candidate-v71-pd/…-v71-pd.dtb   (8abdbd8f…)
      = 4 × qcom,protection-domain = "avs/audio", "msm/adsp/audio_pd"
内核: v72a1b 血缘 + 0017 诊断补丁（全部是新增打印，0 行删除）
音频: 冻结（q6afe 仍只有 0015 的 vote 修复）
```

即：**功能上只改了"AP 是否会注册 PDR listener"这一件事**，其余全部是观测手段。
（0017 里另有两处非打印的行为差异：HELLO 3→1、`remove()` 先停 work 再 unregister。
逐 hunk 的控制流审计见 `docs/v72b-preflight-audit.md` §1。）

---

## 2. 0017 补丁做了什么（156 行新增，0 删除，4 文件）

| 文件 | 改动 |
|---|---|
| `net/qrtr/smd.c` | HELLO 由 3 次降为 **1 次**（+3 s）。已证单播 HELLO 被忽略，多发给实验加噪声；`remove()` 改为 `removing → cancel_delayed_work_sync → unregister`（副作用：ADSP stop 可能慢到 10 s） |
| `net/qrtr/af_qrtr.c` | 新增 **NEW_SERVER 解码**：`svc/inst/node/port` 直接从线上读；前 8 个包额外 64 B hexdump |
| `net/qrtr/qrtr.h` | 原型 |
| `soc/qcom/pdr_interface.c` | `pr_info` 覆盖：locator announced / locator gone / lookup added / handle allocated |

`pdr_ind_cb()` 里原有的 `PDR: Indication received from %s, state: 0x%x` 保留，
它才是 PD UP/DOWN 的唯一直接证据。

为什么加 PDR 的注册侧日志：v72a1b 那轮只看"`Adding APR/GPR dev` 有没有推迟"，
无法区分"没注册"与"注册了但没等到通知"。现在四个状态点分别可见。

---

## 3. 产物与校验

| 项 | 值 |
|---|---|
| `out/candidate-v72b-pd/Image-mrr-w29` | `770b31ca…`（v72a1b 为 `3ad54733…`） |
| `Image-mrr-w29.gz` | `f0a3c189…` = FIT 内 kernel 哈希（已核对） |
| DTB | `8abdbd8f…`，与 `out/candidate-v71-pd/` **逐字节相同** |
| `recovery-mrr-w29.img` | `9656e857…`（FIT size 36002972 @0x2000000） |
| `recovery_vbmeta…img` | `fa71290a…`，与 v70/v71/v72a1b **完全相同** |
| config 漂移 | 仅 `CONFIG_SND_SOC_MRR_KONA` 丢失（与 v70 起一致） |
| 补丁正向应用 | `CHECK_OK / APPLY_OK / SOURCE_MATCHES_CANDIDATE` |

脚本：`build-candidate-v72b-pd.sh`、`build-dualboot-recovery-v72b.sh`、
`flash-dualboot-recovery-v72b.ps1`（默认干跑）。

---

## 4. 启动后要读的七行

| 日志 | 含义 | 缺失说明 |
|---|---|---|
| `PDR: v72b handle allocated` | apr 的 probe 走到 `pdr_handle_alloc` | DTB 属性没生效 / 驱动没绑上 |
| `PDR: v72b lookup added service='avs/audio' path='msm/adsp/audio_pd'` | 订阅意图已登记 | 属性不在 apr 的直接子节点上 |
| `PDR: v72b locator announced node=1 port=16385` | QMI locator 找到（预期 node 1 = 本地 pd-mapper） | QRTR client 通道没通 |
| `PDR: service lookup for avs/audio failed: …` | 取域列表失败（**成功时静默**） | 无此行 = 已拿到 instance 74 |
| `qrtr: RX new-server svc=0x42 inst=0x4a01 node=5 port=3` | 找到 audio_pd 的 servreg notifier | 无此行 = DSP 没回 NEW_SERVER（比"PD down"更早的断点） |
| `PDR: Indication received …, state: 0x1fffffff` | STATE_UPDATED = **UP**（`0xfffffff` 是 DOWN） | 对端没发，或 notifier 未绑定 |
| `Adding APR/GPR dev` 与 `Indication` 的**先后** | UP 先、注册后 = 属性生效（实测 UP 1.127754 → 注册 1.128255） | 注册早于 indication = 仍在走默认路径 |

判读：

| 观测 | 结论 |
|---|---|
| 有 UP，APR 随后注册，**vote 未触发** | 实测结果：机器驱动缺失 → 无人 request AFE 时钟，vote 不会发生（不是 vote 失败） |
| 有 UP，APR 注册，vote 仍超时 | 转向 AFE 参数 / hw_block_id；这不构成 H4 的证据 |
| 有注册、无 indication | 看 `RX new-server svc=0x42` 是否出现，再分"没订阅"与"订阅了没上报" |
| 无任何 `PDR: v72b` 行 | DTS 属性/兼容性没匹配上，先查 DT |
| ~~1.1 s 处仍有 `Adding APR/GPR dev`~~ | **该判据已证伪**：UP 本就在 1.127 s 到达，见文首说明 |
| DSP 仍对 HELLO 零应答 | 只说明它不主动回话；**不能**据此认定 H4 成立 |

判读已按"PDR 五环逐环"重写，完整表见 `docs/v72b-preflight-audit.md` §5。
这里保留的只是骨架。

**四条纪律**（本轮新增）：

1. `state UP` 不等于 vote 会成功；没有 indication 也不等于 DSP 内部 audio_pd 没起。
2. 负证据（沉默、零应答、没报错）只能用来排除观测手段，不能用来证实机制。
3. 不同时动 AFE vote / SoundWire pinctrl / WCD938x。
4. 不把 v72a1b 与 v72b 的全部日志差异都归因于 DTB（差异清单见 preflight §2）。

---

## 5. 刷写前置条件

1. 设备进 fastboot（用户态无法切换）。
2. **不要**尝试在 fastboot 下开 COM27：它是 Linux 侧的 USB gadget，fastboot 阶段不存在。
   启动日志只能等 Linux 起来后 `dmesg` 取；卡死则本轮无日志，需重新刷回 v61。
3. 首次启动后不重启，先取完整 `dmesg`。
4. 回滚：`out/dualboot-mrr-w29-v61/`（稳定）。

v70 / v71 / v72a1b / v72b 四份镜像全部保留，vbmeta 自 v70 起未变。
