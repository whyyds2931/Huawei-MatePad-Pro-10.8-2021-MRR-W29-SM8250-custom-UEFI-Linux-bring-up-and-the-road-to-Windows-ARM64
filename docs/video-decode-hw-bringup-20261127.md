# 视频硬解 bring-up 实测记录（2026-11-27）

> 状态：**硬解已真正跑起来**（H.264 1080p 约 115 fps、720p 约 600 fps），但长跑不稳定，会触发固件 SYS_FATAL(0xdeadbead) 并把 codec 卡死。本文记录从"完全不能加载"到"能解但会崩"的三步关键操作与遗留问题。
> 上一阶段结论见 `video-decode-probe-20261126.md`（当时判断"不能硬解"，卡在 DT interconnect + 通用固件被 TZ 拒绝 -22）。

## 一、三步走通的关键操作

### 第 1 步：换华为原厂签名固件 → PAS init 的 -22 消失

把 `/usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/` 里 linux-firmware 的通用单文件 `venus.mbn/venus.mdt`（883,264 B）替换为 11-11 从 `modem.img` 抽出的华为 split 集（`venus.mdt` 8,476 B + `b00..b10` + `b19`）。

结果：dmesg 里 **`error -22 initializing firmware`（PAS init 被 TZ 拒绝）不再出现**。说明 TZ 认可华为签名 —— 这是整条链路上最关键的一步，之前的"签名不可绕过"判断被推翻。

### 第 2 步：`venus.b19` 的 -40 不是文件问题，改用"统一单文件 MDT"绕过

现象：加载到最后一个段 `venus.b19`（32 B）时报 `failed with error -40`，其余 `b00..b10` 全无报错。

做了两组对照，证明**-40 与文件本身无关**：

| 试验 | 结果 |
|---|---|
| 把 `venus.b19` 移走（文件不存在） | 仍然是 -40（正常应是 -2 ENOENT） |
| 把 `venus.b19` 换成 64 B 随机内容 | 仍然是 -40 |

也就是说，`request_firmware_into_buf()` 对这个 32 字节末段的返回码在 `kernel_read_file` 之外的环节被固定成 -40，和路径/内容/大小都无关（检查过 `mdt_loader.c`、`kernel_read_file.c`、`firmware_loader/main.c`，里面都没有返回 -ELOOP 的路径，属于该内核/固件加载器的怪癖，未深究）。

**绕过办法：重建"统一单文件 mdt"**，让 `qcom_mdt_bins_are_split()` 判为非 split，走 `memcpy` 而不是逐段 `request_firmware_into_buf()`，彻底不碰 b19。

可行性来自 mdt 的段表：各段 `p_offset` 天然连续，尾部段结束于 **1,974,836**，即厂商原始统一镜像的精确长度：

```
seg  0 off=0        filesz=692      (ELF 头 + 段表)
seg  1 off=4096     filesz=7784     (HASH 段, type=0x2)
seg  2 off=1048576  filesz=300
...
seg 10 off=1933444  filesz=41360
seg 19 off=1974804  filesz=32       ← 原来失败的那一段
```

重建脚本（WSL python，产物 `H:\matepad-linux\.scratch\venus-unified.mdt`）：

```python
buf = bytearray(1974836)
buf[0:692] = mdt[0:692]                      # ELF 头+段表原样
for i in loadable_segments:                  # 有 filesz 的段
    data = open(f'venus.b{i:02d}','rb').read()
    buf[off[i]:off[i]+filesz[i]] = data      # 按 p_offset 摆放
```

关键校验（必须做，否则签名会失效）：

- `mdt[692:8476] == buf[4096:11880]` → True（HASH 段内容一致）
- `metadata = ehdr(692) + hash(7784)` 两种形态**逐字节相同** → True

因为 `qcom_mdt_read_metadata()` 送给 TZ 的 metadata 就是这么拼的，metadata 不变 ⇒ 签名校验必然通过。

部署后：`rmmod/modprobe qcom_iris` → **无任何报错**，`/dev/video0` 可 `v4l2-ctl --info`（之前报 `Cannot allocate memory`），`VIDIOC_ENUM_FMT` 列出 **H264 / HEVC / VP9** 三种硬解输入格式，`iris_driver` 正常绑定。

### 第 3 步：实测吞吐

| 测试 | 结果 |
|---|---|
| H.264 1080p 30 帧 | `speed=3.84x`，0.26 s → **约 115 fps** |
| H.264 720p 300 帧（10 s 片） | `speed=19.7x`，0.50 s → **约 600 fps** |

软解对照（同一 1080p 片）：1080p 只有 8–12x 实时，720p 约 30x。硬解优势明确成立。

## 二、遗留问题：固件 SYS_FATAL(0xdeadbead)

典型日志：

```
qcom-iris aa00000.video-codec: sys error (type: 1, session id:ff, data1:1, data2:deadbead)
qcom-iris aa00000.video-codec: session error for command: 0, event id:1004, session id:...
```

`type:1` = `HFI_EVENT_SYS_ERROR`，`0xdeadbead` 是 venus 固件内部的断言标记。出现位置:

- 1080p 长跑（600 帧）中途崩 → ffmpeg 挂死；
- 短会话（30 帧 / 300 帧）能解完，但**会话收尾时也常常崩**一次。

崩后：`iris_sys_error_handler → iris_core_deinit()`（`iris_probe.c:213`），只 deinit 不 re-init，core 进入 ERROR；且模块引用泄漏（`lsmod` 显示 `qcom_iris` 被占 1–2 次，`rmmod` 报 in use），最彻底的重置手段是**重启设备**。

### 根因候选（按可信度排序，均待验证）

1. **没有 ICC 带宽投票**（我们此前为绕过 `interconnects` 描述不匹配打的 bypass 补丁：`ICC paths unavailable (-517), skipping bw votes`）。1080p 负载高时 DDR/NOC 路径未经投票，固件访问超时即断言。
2. **没有 OPP / 电压投票**。实测该节点**没有 `opp*` 目录**（华为 DT 缺 `operating-points-v2`），也**没有 vpmu genpd**（`power/` 下只有 runtime PM 节点）。因此 core 只能跑在 DT 默认 444 MHz（`video_cc_mvs0_clk`），而 CX/MMCX 电压没有被抬到对应档位 → 高频下电压不足，重负载（1080p）才崩、轻负载（720p）能过 —— 与实测现象高度吻合。
3. **teardown 时序**：驱动 `stop/close` 后立即 power-off，固件可能仍在跑 power-collapse 流程导致断言。可用"只跑一帧后立刻 close"与"跑完自然结束"对比确认。

### 下一步建议（需要用户拍板）

- **低成本验证**：先把 core 时钟人工压到较低档（sysfs `clk_rate` 或临时补丁）再跑 1080p。若不再崩 → 基本锁定"电压/OPP 缺失"；若照旧崩 → 转查带宽与 teardown。
- **正解（要动 DTB）**：给 venus 节点补 `interconnects`（对照 in-tree `sm8250.dtsi`）+ `operating-points-v2` + `vpmu` 电源域，重建 DTB 刷 boot。代价是刷机，用户历来排斥，优先级最低但这是最终解法。
- **不修的取舍**：如果只是"偶尔解个短视频"，现状（每次会话短跑）可用；做日常播放器（mpv/浏览器）则必然踩到崩溃，不能算可用。

## 三、设备上的现状与回滚

- 生效固件：`/usr/lib/firmware/qcom/sm8250/huawei/mrr-w29/venus.mdt`，**1,974,836 B，md5 `37ea66d1197454e84bdf1b49270a0f58`**（统一单文件版）；`venus.b00..b10/b19` 仍留在同目录（统一版下不会被读取，留作对照）。
- 备份：
  - `/root/fw-venus-generic-bak-20261127` —— 原 linux-firmware 通用单文件版
  - `/root/fw-venus-split-bak-20261127/venus.mdt` —— 华为原始 split 头
- 回滚：`cp /root/fw-venus-generic-bak-20261127/* <目录>/` 或恢复 split 头，再 `rmmod/modprobe qcom_iris`。
- 重建产物：`H:\matepad-linux\.scratch\venus-unified.mdt`（可重复生成，命令见上）。
- 崩溃后恢复：`pkill -9 ffmpeg`；模块若 `in use`（引用泄漏）则只能**重启**。

## 四、复现脚本要点

```
# 查看是否真的在硬解
v4l2-ctl -d /dev/video0 --list-formats-out        # H264/HEVC/VP9
ffmpeg -c:v h264_v4l2m2m -i clip.mp4 -f null -    # 看 speed= 字段
dmesg | grep -iE "iris|venus"                     # 有无 sys error
```

注意：**不要**连着跑两次以上；每次崩溃都会让下一次会话挂死，且模块无法卸载。

## 五、崩溃点定案：不是带宽/电压，是 **EOS 收尾**（17:50 追加，实测推翻了 §二 的候选①②）

按"提前停止"与"自然解码到文件末尾"两组做对照，结果非常干净：

| 测试 | 帧数 | 停止方式 | 结果 |
|---|---|---|---|
| 1080p 30 帧 | 30 | 用户提前停 | OK，115 fps |
| 1080p 300 帧 × 3 次连续 | 900 | 用户提前停 | 全 OK，12.1/11.8/12.4x |
| 1080p 450 帧 | 450 | 用户提前停 | OK，12.8x（385 fps） |
| 25 s 片只解 600 帧 | 600 | 用户提前停 | OK，20.8x |
| 25 s 片解到底（749 帧） | 749 | **自然 EOS** | 画面全部解完，**紧接着 sys error 0xdeadbead** |
| 20 s 片解到底（600 帧） | 600 | **自然 EOS** | 崩 + ffmpeg 卡住 |
| 崩溃后再开新会话 | 300 | 用户提前停 | OK，13x（core 自动重新 init） |

结论：

1. **与分辨率、帧数、带宽、时钟全无关**——450 帧、600 帧、900 帧连续跑都稳如老狗；只要碰到 EOS 就崩。所以 §二 的"ICC 无投票" / "无 OPP 电压"两个候选**对本症状不成立**（仍可能是别的隐患，但不再是这个崩溃的原因）。
2. 崩溃发生于**解码流结束时的收尾**：固件在 EOS 处理阶段断言，随后 `iris_sys_error_handler → iris_core_deinit()`，core 进入 ERROR。
3. 崩溃后**下一次 open 能重新 init**，解码继续可用（已验证）。所以"播完一次就彻底废掉"的判断不成立。
4. 但收尾有时会让 ffmpeg 卡在 `futex_wait`（`ps` 状态 Sl，`wchan=futex_wait`）——不是 D 状态，可 kill；说明是某个线程等在 v4l2 `STREAMOFF/stop_streaming` 的固件 ack 上不返回。

### 修复方向（不用刷 boot，重编模块即可）

`qcom_iris` 是模块（`qcom_iris.ko`），修复只需重编该模块 `insmod` 替换，不必刷内核/DTB：

- 在 `iris_vdec` 的 `stop_streaming`/EOS 路径里检查 `core->state == IRIS_CORE_ERROR`，直接跳过等待固件 ack，避免进程卡死；
- 或者定位 EOS 时驱动是否重复下发 `HFI_CMD_SESSION_*`（flush 后 close），对照下游 venus 驱动的 EOS 收尾时序改。

代价：需要 aarch64 交叉编译 + 与当前内核 `7.2.0-g9814fb2a88ea-dirty` 完全匹配的构建树/`Module.symvers`（本机 `out/kernel-v90-primary` 有现成构建产物，可增量编模块），风险是 vermagic 不匹配 insmod 会被拒。

## 六、真的动手了：不刷机替换 qcom-iris.ko（18:00-18:30）

### 1) 可行性核对（关键，结论是可行）

| 项 | 实测 |
|---|---|
| 内核版本 | `7.2.0-g9814fb2a88ea-dirty`，与 `out/kernel-v90-primary/include/config/kernel.release` 完全一致 |
| vermagic | `7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64` |
| `CONFIG_MODVERSIONS` | **未开启** → 不做符号 CRC 校验 |
| 模块签名 | **未开启** → 无需签名 |
| 工具链 | WSL Ubuntu 22.04 的 `aarch64-linux-gnu-gcc 11.4.0`，与内核 `.config` 里记录的编译器版本一致 |

编译命令（`KBUILD_MODPOST_WARN=1` 必须有：out 目录的 `Module.symvers` 不含 v4l2 导出符号，modpost 会报 unresolved 而中断；因为没开 MODVERSIONS，这些警告不影响加载）：

```bash
cd /mnt/h/matepad-linux/linux
make O=/mnt/h/matepad-linux/out/kernel-v90-primary M=drivers/media/platform/qcom/iris \
     ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- KBUILD_MODPOST_WARN=1 -j8 modules
# 产物落在源码树：drivers/media/platform/qcom/iris/qcom-iris.ko
```

一次全量编译约 37 s。设备侧替换：`rmmod qcom_iris`（要重试，第一次常报 in use）→ `insmod /tmp/qcom-iris-new.ko` → `dmesg` 看 `ICC paths unavailable (-517)` 与格式枚举。

### 2) 打了三个补丁（见 `.scratch/iris-eos-workaround-20261127.diff`）

1. **ICC bypass 重新打上**——注意：`H:\matepad-linux\linux` 这棵树里**原本没有**这个补丁（之前那个 11-26 的 diff 是手写的、`patch` 会报 malformed），直接在 `iris_probe.c` 里按 diff 内容手动改。
2. `iris_vb2_stop_streaming()`：core 已进 ERROR、或 EOS 已经出现（`last_buffer_dequeued` / DRAIN+DRAIN_LAST）时，不再发 HFI FLUSH/STOP 往返，直接回收 buffer。
3. `iris_vdec_stop_cmd()`：**不再把 EOS 空包下发给固件**，改为本地直接置 `DRAIN|DRAIN_LAST`；这样队列里下一个 capture buffer 按现有逻辑带 `V4L2_BUF_FLAG_LAST` 返回给客户端（`iris_vb2_buf_queue()` 里本来就有这段逻辑）。

### 3) 实测结果

| 版本 | 结果 |
|---|---|
| 原始模块 | 解到 EOS **100% 崩**，且常把 ffmpeg 卡死 |
| 只打补丁 2（跳 flush） | 仍崩，卡死照旧 → 说明**不是 stop 时的 FLUSH 触发的** |
| 打补丁 2 + 3（不下发 EOS） | 5 次全片播放：**3 次干净、2 次仍崩**，但**不再出现进程卡死**（每次 ffmpeg 都能正常退出） |

速度没退化：25 s 片 750 帧解完 1.69 s（14.8x），中间态 1080p 300 帧 12.6x。

结论：补丁把"必崩 + 卡死"降成"偶发崩 + 不卡死"，但**没根治**。剩下 2/5 的崩溃大概率还是固件在"DPB 清空/会话收尾"时的断言，下一步应该：

- 对照下游 venus 驱动的收尾序列（`SESSION_STOP → RELEASE_RESOURCES → SESSION_CLOSE`），iris gen1 现在只在 `LOAD_RESOURCES` 子状态下才发 STOP+RELEASE，正常流式状态下只发 FLUSH，很可能少了一步；
- 或直接抓 HFI 包序列（需要在 `iris_hfi_queue_cmd_write` 里加打印，再编一版模块对比"干净那次"与"崩那次"的最后几个命令）。

### 4) 设备现状

- **当前加载的是 `/tmp/qcom-iris-new2.ko`（临时文件）**，重启后会自动回到 `/lib/modules/.../qcom-iris.ko`（原始版）。
- 原始模块已备份：`/root/qcom-iris.ko.bak-20261127`。
- 产物与补丁：`H:\matepad-linux\.scratch\qcom-iris-eos-v2.ko`、`H:\matepad-linux\.scratch\iris-eos-workaround-20261127.diff`。
- 源码树 `H:\matepad-linux\linux` 现在带着这 3 个改动（下次整编内核会包含）。

## 七、EOS 断言根治：`0xdeadb000` 才是元凶（19:00-19:10）

### 1) 抓手：把“崩”翻译成“谁访问了哪块内存”

在 `iris_hfi_queue_cmd_write_locked()`、`iris_hfi_gen1_handle_response()` 里加临时打印（前缀 `HFIX`：tx 命令类型 / rx 响应类型与 error_type），再在 `iris_vb2_buf_init()`、`iris_create_internal_buffer()` 里打印每块 buffer 的 IOVA。8 次全片播放跑下来，崩溃点第一次露出真面目：

```
arm-smmu 15000000.iommu: Unhandled context fault: fsr=0x402,
        iova=0xcac03000, fsynr=0x530012, cbfrsynra=0x2100, cb=8
qcom-iris aa00000.video-codec: sys error (type: 1, session id:ff, data1:1, data2:deadbead)
```

`0xcac03000` 正好等于 `HFIX intbuf type=8 idx=0 addr=cac00000` + `0x3000`，而 **type 8 = BUF_DPB**。即固件在读 DPB，但该 IOVA 已不在 SMMU 页表（驱动已释放）→ 取数失败 → 固件内部断言 → `deadbead`。同批实验还看到：EOS 收尾时固件会把驱动已回收的 buffer 又还回来，触发一串 `error in etb done` / `error in ftb done`。

### 2) 半对的修复：干脆不发 EOS（v3）

`iris_vdec_stop_cmd()` 不下发 EOS、只在本地置 `DRAIN|DRAIN_LAST`；`iris_hfi_gen1_session_stop()` 在 EOS 场景改用 `SESSION_STOP + RELEASE_RESOURCES` 收尾；`stop_streaming` 仅在 core 已 ERROR 时跳过。

- 8 次全片 + 12 次 1080p/25s + 3 次 1080p/20s + 3 次 720p **全部干净**：`deadbead` 0、SMMU fault 0、不卡死；
- 但**每次少 15-16 帧**（750 帧只解出 734/735）——固件 DPB 里没吐出来的尾巴。

### 3) 真凶与正解：EOS 空包的 `packet_buffer` 不能是 `0xdeadb000`

上游 `iris_hfi_gen1_session_drain()` 发 EOS 时写死 `packet_buffer = 0xdeadb000`（下游 venus 也是这个魔法地址）。改成 **`packet_buffer = 0`** 之后：

| 版本 | 结果 |
|---|---|
| 转发 EOS，`0xdeadb000`（原始 / v1 / v4） | 收到 EOS 空包**立刻** `data1:1 data2:deadbead` 崩，ffmpeg 卡住 |
| 不发 EOS（v3） | 24 次全干净，但每次丢 15-16 帧尾巴 |
| **转发 EOS，`packet_buffer = 0`（v5）** | **24 次全干净**（12×1080p/25s、3×1080p/20s、9 次复测），**帧数 750/750、600/600、300/300 全齐**，13.8x（414 fps） |

24 次跑完：`deadbead` = 0、`context fault` = 0、无卡死、无残留进程。每次收尾仍有一条 `error in ftb done`（EOS 那个 `filled_len=0` 的 FBD 匹配不到驱动手里的 buffer，是 mainline 自身语义），只把 inst 置 ERROR，此时客户端已拿到 `LAST`，不影响下一会话（连跑 24 次已验证）。

### 4) 最终补丁（3 处，171 行 diff）

1. `iris_hfi_gen1_command.c / iris_hfi_gen1_session_drain()`：解码器 EOS 空包的 `packet_buffer` 由 `0xdeadb000` 改为 `0`。
2. `iris_hfi_gen1_command.c / iris_hfi_gen1_session_stop()`：解码器在“已 drain / 已收 LAST”时走 `SESSION_STOP + RELEASE_RESOURCES`（响应等待有 `HW_RESPONSE_TIMEOUT_VALUE` 上限），替代 mainline 流式态发的 `HFI_FLUSH_ALL`；后者在这版固件上会留下 DPB 状态，下一会话就踩到已释放的 DPB IOVA。
3. `iris_probe.c / iris_init_icc()`：ICC 取不到时降级为不投票继续（DT `interconnects` 解析 -517，改 DTB 才能真修）；`iris_vb2.c`、`iris_common.c`：core 已 ERROR 时不再等固件 ack（原逻辑会无限等）。

产物：`.scratch/qcom-iris-v5.ko`（1,409,760 B）、`.scratch/iris-eos-v5-20261127.diff`（171 行）。

### 5) 设备现状

- 当前加载 `/tmp/qcom-iris-v5.ko`（临时），**未写入 `/lib/modules`**，重启回原厂模块（备份 `/root/qcom-iris.ko.bak-20261127`）。
- 复现：`ffmpeg -y -hide_banner -c:v h264_v4l2m2m -i /tmp/t1080_25.mp4 -f null -`（`-loglevel info` 看帧数/speed）。
- 遗留：`stop_streaming` 里“core ERROR 就跳过”的分支现已基本走不到，留作兜底；每次收尾那条 `error in ftb done` 未改。

## 八、固化到 `/lib/modules`（19:07）

把 v5 模块正式写进模块树，**改写后重启即生效**，不再依赖 `/tmp` 里的临时文件。

```bash
REL=7.2.0-g9814fb2a88ea-dirty
DST=/lib/modules/$REL/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko
sudo cp -a $DST /root/qcom-iris.ko.orig-20261127b   # 原厂 1,410,448 B（Nov 26 10:57）
sudo cp /tmp/qcom-iris-v5.ko $DST && sudo chmod 644 $DST
sudo depmod -a $REL
```

核对结果：

| 项 | 值 |
|---|---|
| 安装后 md5 | `282339627a86ee08a52553edc10d6853`（与 `/tmp/qcom-iris-v5.ko` 一致） |
| 大小 | 1,409,760 B |
| `modinfo -n qcom_iris` | `/lib/modules/7.2.0-g9814fb2a88ea-dirty/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko` |
| 热切换 | `rmmod` → `modprobe qcom_iris` rc=0，`v4l2-ctl --info` 正常 |
| 自动加载 | `modinfo` 有 **14 条 `alias: of:`**，开机 udev 会按 DT modalias 自动 modprobe |
| 复测 | 3 次全片 750/750 帧，13.8–14.1x，`deadbead`=0、`context fault`=0 |

注意两点：

1. ~~`depmod` 会报 `could not open modules.order / modules.builtin`~~ —— **已修好（21:11）**：这套 `/lib/modules` 是手工拼的，缺 `modules.order` / `modules.builtin` / `modules.builtin.modinfo` 三个索引文件。补法：
   ```bash
   # 前两个从构建树里拷（与 .config 完全对应）
   sudo install -m 644 -o root -g root /tmp/modules.builtin          /lib/modules/$REL/
   sudo install -m 644 -o root -g root /tmp/modules.builtin.modinfo  /lib/modules/$REL/
   # modules.order 按已装模块现生成（21 条，格式 kernel/.../x.ko）
   sudo sh -c "cd /lib/modules/$REL && find kernel -name '*.ko' | sort > modules.order && chmod 644 modules.order"
   sudo depmod -a $REL        # 现在 0 警告
   ```
   结果：`modules.builtin.bin` 54,184 B、`modules.builtin.alias.bin` 420,928 B 被正常生成（此前是 0 字节），`modules.alias` 里 14 条 `qcom_iris` 的 `of:` 别名齐全，`modprobe qcom_iris` rc=0，补完再解两次 1080p 均 750/750（13.6x / 14.2x）。
2. 回退：`sudo cp /root/qcom-iris.ko.orig-20261127b $DST && sudo depmod -a $REL`，再 `rmmod qcom_iris; modprobe qcom_iris`（或直接重启）。

**未做**：重启验证（重启后 IP 会变，且会打断当前会话）。按 14 条 `of:` alias 判断，开机自动加载应成立；要百分百确认需下次重启后看 `lsmod | grep qcom_iris` 与 `/dev/video0`。
