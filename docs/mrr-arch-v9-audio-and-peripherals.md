# MRR-W29 Arch v9：音频四槽修复 + 外设集成验证

日期：2026-11-21（Asia/Shanghai）
启动包：`out/arch-flash-arch-v9/`（recovery `5b3f11b2c45e…`，vbmeta `fa71290a…`）

## 一、音频：为什么“又不行了”，以及真正的修法

### 根因

`arch-v6/v7` 那版内核缺“TDM 端口先加入 AFE group 0x9100”这段，DSP 直接拒绝
`AFE_PORT_CMD_SET_PARAM_V2 (0x100ef)`，表现为 `AFE enable for port 0x9000 failed -22`。
v7 补上 group 之后又暴露出第二层问题：

```
TDM payload: port=0x9000 rate=48000 channels=2 bit_width=16 ... mask=0x3 map=0,1,65535,65535
TDM slot mapping ret=-22
```

即端口帧几何被 PCM 参数压成 2 声道/16 bit，与四声道 group 不一致，DSP 报 EBADPARAM。

### 修复（两层）

1. **内核**：`q6tdm_hw_params()`（`sound/soc/qcom/qdsp6/q6afe-dai.c`）对
   `PRIMARY_TDM_RX_0` / `TERTIARY_TDM_RX_0` 固定帧几何，不再继承 PCM 参数：
   `num_channels=4, bit_width=32, nslots_per_frame=4, slot_width=32,
   slot_mask=0xf, ch_mapping=0/4/8/12`。与 v102 已验证的报文完全一致。
2. **用户态**：`PRIMARY_TDM_RX_0 Audio Mixer MultiMedia1`（numid 184）必须打开，
   否则 FE→BE 的 DAPM 路由不存在，`ADM_CMD_MATRIX_MAP_ROUTINGS_V5 (0x10325)`
   被 DSP 以 EBADPARAM 拒绝，用户态 `write()` 立刻得到 EIO。
   Arch 没有 UCM，因此新增 `mrr-audio-route.service`（oneshot，`amixer cset numid=184 1`），
   已 enable，并 `alsactl store` 兜底。

### 真机证据（v9，内核 `7.2.0-g9814fb2a88ea-dirty`）

```
TDM slot mapping: port=0x9000 channels=4 bitwidth=32 align=0 map=0,4,8,12
TDM slot mapping ret=0 port=0x9000
TDM DEVICE_START ret=0 port=0x9000 token=24
TDM group enable ret=0 group=0x9100 enable=1
```

`speaker-test -D hw:0,0 -c 4 -r 48000 -f S16_LE` 连续播放 8 秒（超时杀掉，rc=124），
全程无 0x10325、无写错误；四颗 AW882xx 均绑定 `aw882xx_smartpa`。

日志：`logs/verify/audio-v8-check.txt`、`audio-v8-diag.txt`、`audio-v8-route2.txt`、
`audio-v8-pa.txt`、`audio-v8-persist.txt`、`verify-v9.txt`、`scan-audio-v9.txt`。

## 二、外设逐个补齐

| 外设 | 结论 | 依据 |
|---|---|---|
| 陀螺仪/重力 | 可用，`/dev/input/event5`(mrr-ssc-gravity)、`event6`(mrr-ssc-gyroscope)，有连续数据 | `logs/verify/input-v8.txt`、`sensor-data-v8.txt` |
| 传感器链路 | `slpi`/`adsp` 均 running；`/dev/fastrpc-sdsp` 存在；`mrr-sensors.service` 自启 | `status-v8b.txt`、`slpi-v8.txt` |
| 振动器 | `leds-qpnp-vibrator-gpio.ko` 已装载，`/sys/class/leds/vibrator` | `install-periph2.txt` |
| 触摸 | GT7382 绑定 bus13/0x5d，`event4` | 历史记录 + v9 自检 |
| 背光 | 两个模块按 `g9814` 重编后可用（`mrr_rt8555_diag`），已随 `mrr-peripherals.service` 开机加载 | `install-periph2.txt`、`verify-v9.txt` |
| 蓝牙 | 固件 `qca/htbtfw20.tlv` + `mrr_htnv20.bin` 下载完成；适配器 `55:44:33:22:11:02`、`Powered=true`、UUID 齐全；PipeWire A2DP 端点已注册 | `bt2-v8.txt`、`btprops-v9.txt` |

### 背光模块的两个坑

1. 旧模块 vermagic 是 `7.2.0-g71f4068cb254-dirty`（用错了源码树），必须按
   `~/matepad-linux-kernel`（`9814fb2a8`）重编。
2. `KBUILD_EXTRA_SYMBOLS=vmlinux.symvers` 会和输出目录自带的 `Module.symvers` 重复导出，
   modpost 报 “exported twice”。外挂模块直接用 `make M=... modules`，不要再传该变量。

### 蓝牙的两个坑

1. `firmware-name` 由 DTB 指定为 `mrr_htnv20.bin`，内核按文件名找，不再要求 `htnv20.bin`。
2. 控制器一开始是“未配置”（`local-bd-address` 缺失，`HCIDEVUP` 返回 EOPNOTSUPP）。
   在 DTB 的 `bluetooth` 节点加 `local-bd-address = [02 11 22 33 44 55]` 后，
   BlueZ 正常创建 `/org/bluez/hci0` 并自动上电。

## 三、关于“为什么又要全量重编”

不是每次都全量。第一次后台编译被会话回收，`make` 在 syncconfig 阶段被杀，
删掉了 `include/config/auto.conf` 与 `include/generated/autoconf.h`，所有目标失效，
下一次只能全量。改用 `setsid nohup ... & disown` 彻底脱离会话后编译稳定跑完。

现在构建目录是一致的，增量成立：无改动再跑 `make ... Image` 只需 6 秒；
改一个 `.c` 只重编该文件并重链。另外 `H:\matepad-linux\linux` 只是副本，
**只能**用 `~/matepad-linux-kernel` 编译，否则版本串变成 `g71f4068cb254-dirty`，
装机模块 vermagic 全失配。

## 四、仍待处理

- WiFi 需要真实 SSID+密码才能联网（当前只有 lo）。
- 蓝牙 `StartDiscovery` 返回成功后 `Discovering` 仍为 false，需要用 `btmgmt` 复核扫描。
- `qcom_q6v5_pas 5c00000.remoteproc: Handover signaled, but it already happened`
  每 ~0.2 s 刷屏，把 dmesg 环缓冲冲掉（早期启动日志已不可见），来源未定位。
