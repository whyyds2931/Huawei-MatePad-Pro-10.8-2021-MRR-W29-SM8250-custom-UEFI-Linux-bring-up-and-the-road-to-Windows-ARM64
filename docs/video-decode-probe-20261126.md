# MatePad Pro MRR-W29 视频硬解能力探测（2026-11-26）

结论先行：**当前不能硬解，只能软解。** 硬件通路在 DT 里是开着的，驱动也补上了，
但卡在两道门：DT 的 interconnect 描述不对（已用模块补丁绕过），以及华为 TZ 拒绝
通用 Qualcomm venus 固件（PAS init 返回 -22）。

## 一、现状取证（mic4-smp2p13，内核 7.2.0-g9814fb2a88ea-dirty #31）

| 项目 | 结果 |
|---|---|
| `/dev/video*`、`/dev/media*` | 探测前全无 |
| `/sys/class/video4linux/*` | 空 |
| DT `soc@0/video-codec@aa00000` | 存在，`compatible=qcom,sm8250-venus`，`status=okay`，clocks/iommus/power-domains/memory-region 齐全，`firmware-name=qcom/sm8250/huawei/mrr-w29/venus.mdt` |
| 内核配置 | `CONFIG_MEDIA_SUPPORT=m`、`CONFIG_VIDEO_QCOM_VENUS=m`、`CONFIG_VIDEO_QCOM_IRIS=m`、`CONFIG_VIDEOBUF2_*=m` |
| 模块树 | `kernel/drivers/media/platform/qcom` 目录都不存在，`modprobe venus` 报 Module not found |
| 固件 | `/lib/firmware/qcom/venus-5.2/venus.mbn`（883,264B，ELF32 ARM），`venus.mdt` 是指向它的符号链接 |
| 用户态 | ffmpeg 9.0.2 带 `h264/hevc/vp8/vp9/mpeg2_v4l2m2m` 解码器；Mesa 26.2.7、libva 2.24.1；无 mpv、无 gst v4l2codecs |
| 软解实测 | 720p H.264 `-c:v h264` → **30.2x 实时** |

## 二、为跑通硬解做的动作（均未刷机、未改 Image）

1. 从 `out/kernel-v90-primary` 增量编译 media 栈（WSL，`KBUILD_MODPOST_WARN=1`
   以绕开跨模块符号的 modpost 报错）：
   - `drivers/media/mc` → `mc.ko`（media_device/media_request/media_entity 的提供者，
     第一批加载时漏了它，才出现一堆 `media_*` Unknown symbol）
   - `drivers/media/v4l2-core` → `videodev.ko`、`v4l2-mem2mem.ko`、`v4l2-h264.ko`、
     `v4l2-vp9.ko` 等
   - `drivers/media/common/videobuf2` → `videobuf2-*.ko`
   - `drivers/media/platform/qcom/iris` → `qcom-iris.ko`（见下）
2. 通过主机 HTTP（`192.168.1.142:8123`）+ 设备 `curl` 推到
   `/usr/lib/modules/7.2.0-g9814fb2a88ea-dirty/kernel/drivers/media/...`，`depmod -a`。
   逐条 `insmod` 顺序：mc → videodev → videobuf2-* → v4l2-mem2mem → venus/iris。
3. **关键发现：SM8250 该由 iris 驱动，不是 venus。**
   `venus/core.c` 里 `qcom,sm8250-venus` 的 match 被
   `#if (!IS_ENABLED(CONFIG_VIDEO_QCOM_IRIS))` 罩着，而本内核
   `CONFIG_VIDEO_QCOM_IRIS=m` → 该条目被编译掉，venus 永远不会 bind；
   iris 的 `iris_dt_match[]`（`iris_probe.c:372`）里才有 `qcom,sm8250-venus`。
4. 装 `qcom-iris.ko` 后，probe 进 deferred，原因
   `/sys/kernel/debug/devices_deferred`：
   `aa00000.video-codec  qcom-iris: error finding src node`，
   源头是 `drivers/interconnect/core.c:525` 的 `dev_err_probe(...)`：
   DT 里 venus 的 `interconnects`（`interconnect-names = cpu-cfg, video-mem`）
   引用的 provider/单元格数与内核 ICC 框架对不上，`of_icc_get_from_provider()`
   直接失败。iris 的 `iris_init_icc()` 用 `devm_of_icc_bulk_get()`，失败即 probe 失败。
5. 用**只改驱动、不动 DT** 的临时补丁绕过 ICC（补丁见
   `.scratch/iris-icc-bypass-20261126.diff`）：`devm_of_icc_bulk_get` 失败时
   只告警并把 `icc_count=0`，继续 probe。重建后 probe 通过 ICC 这一关。
6. 结果：`/dev/video0`、`/dev/video1` 建出来了，但固件加载失败：

```
qcom-iris aa00000.video-codec: ICC paths unavailable (-517), skipping bw votes
qcom-iris aa00000.video-codec: error -22 initializing firmware qcom/sm8250/huawei/mrr-w29/venus.mdt
qcom-iris aa00000.video-codec: firmware download failed
qcom-iris aa00000.video-codec: core init failed
```

## 三、固件这道门的根因

`iris_firmware.c` 的 `iris_load_fw_to_memory()` 走的是 **PAS（TrustZone）路径**：

- `of_reserved_mem_region_to_resource(dev->of_node, 0, &res)` → 成功（memory-region 有效）
- `request_firmware(...)` + `qcom_mdt_get_size()` → 成功（ELF32 ARM 头合法，能算出镜像大小）
- `qcom_mdt_load(dev, fw, fw_name, IRIS_PAS_ID=9, ...)` → 在
  `__qcom_mdt_pas_init()` 里 `qcom_scm_pas_init_image(9, metadata, len)` 返回 **-22**
  （`drivers/soc/qcom/mdt_loader.c:278` 的 "error %d initializing firmware %s"）

即：**metadata 被华为 TZ 判为非法**。现在用的是 Arch `linux-firmware` 里 Qualcomm 的
通用 venus-5.2 镜像，不是华为签名的原厂镜像；零售华为机的 Secure PIL 只认自家签名
（PAS ID 9 = 视频）。这解释了为什么 probe 一路走到固件才断。

另：`iris_fw_load()` 在 PAS 成功后还会调 `qcom_scm_pas_auth_and_reset(9)` 与
`qcom_scm_mem_protect_video_var(...)`，这两步同样只在签名匹配时才过。

## 四、要不要继续、怎么继续（按代价排序）

1. **找华为签名的 venus 固件**（唯一真正能开硬解的路）
   - HarmonyOS 的 vendor 在 `super`（/dev/sda37，7.2G 动态分区）里，需要 `lpunpack`
     或 dm-linear 映射才能读；`recovery_vendor`(sda21, 24M)、`eng_vendor`(sda15, 24M)
     也可先试，看里面有没有 `vendor/firmware/venus.*`
   - 拿到后放进 `/lib/firmware/qcom/sm8250/huawei/mrr-w29/`，保持 DT 的 `firmware-name`
   - 风险：动 super 只读映射不写盘，风险低；但要构造 dm 映射，属新工具链
2. **修 DT 的 interconnects**（否则只能带着 ICC bypass 跑，带宽投票全丢）
   - 对照 in-tree `sm8250.dtsi` 的 `venus` 节点写法，把 `interconnects` /
     `interconnect-names` 改成 `<&icc_mm ...>` 形式；代价是要重编 DTB 并刷 recovery
   - 对硬解画质/稳定性有影响：无带宽投票时高码率 4K 可能 underrun
3. **固化**：把 iris + media 栈进镜像，并把 ICC bypass 换成正确 DT 后撤掉补丁

## 五、当前设备上的残留状态（可回退）

- 已 insmod：`mc`、`videodev`、`videobuf2-*`、`v4l2-mem2mem`、`venus_core/dec/enc`
  （venus 三件套因配置缘故不匹配任何节点，纯占位，可 `rmmod`）
- 已 insmod：`qcom_iris`（带 ICC bypass 的构建），probe 在建出 `/dev/video0/1` 后
  因固件失败而中止；`devices_deferred` 已无该设备
- 落盘文件：`/usr/lib/modules/<rel>/kernel/drivers/media/**`（18+1 个 .ko）、
  `/lib/firmware/qcom/sm8250/huawei/mrr-w29/{venus.mdt,venus.mbn}`（各 883,264B）
- 无任何开机自加载配置，重启即回到"无硬解"的原状；`/dev/video*` 不会自动出现

## 六、给用户的结论

- 现在这台机器**不能**硬解 H.264/HEVC；软解 720p 约 30x、1080p 未测但估计 8–12x、
  4K 基本不可用
- 挡路的不是"没编驱动"，而是 **华为签名固件**（TZ 只认自家镜像）和 **DT 的 ICC 描述**
- 想真开硬解，下一步应当先去 `super`/vendor 里挖华为原厂 venus 固件，而不是继续折腾驱动
