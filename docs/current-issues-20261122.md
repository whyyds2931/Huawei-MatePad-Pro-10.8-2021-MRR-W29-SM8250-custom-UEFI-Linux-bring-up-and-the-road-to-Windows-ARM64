# 2026-11-22 当前版本回归修复

## 屏幕偶发无法唤醒

串口仍然可用时，现场日志曾记录 `DPMS:Off`、`bl_power=0`，而后手工刷新
输出才恢复；这不是 PID 1 或 USB 串口睡死。原生 AUO 面板驱动在 DPMS 的
`unprepare()` 阶段会拉低 reset 并关闭 `vddio`，但项目没有完整公开的 DCS
初始化序列，下一次唤醒依赖不稳定的 DSI 交易。

修复包括：

- 面板驱动不再把 KTZ8866 作为 DRM panel backlight 绑定，避免 DPMS 自动切断
  背光；
- `unprepare()` 保持 reset 释放、`vddio` 上电，允许 compositor 只停/启视频流；
- PowerDevil 三档电源配置的按键动作设为 no-op，logind 也忽略电源/睡眠/合盖
  事件；睡眠 target 继续 mask，直到完整 suspend/resume 路径验证完成。

## 音频回归

2026-11-22 启动日志出现：

```
platform sound: deferred probe pending: snd-mrr-kona: Slimbus7 Playback: codec dai not found
No soundcards found.
```

设备上的 `mrr-radio-audio-load` 是旧版，只加载 AW882xx，没有加载
`snd-soc-spdif-tx.ko`。该 dummy codec 缺失会让整张 Kona 声卡永久 deferred，
不是 TDM 四槽参数回归。

构建脚本现在会把新版 loader、两个 systemd unit 和 route helper 安装到 Arch
桌面镜像；audio-route 要求并等待 `mrr-radio-audio.service`，最多等待 90 秒，
再设置 `PRIMARY_TDM_RX_0 Audio Mixer MultiMedia1`。

另外，`package-stable-v2-drivers.sh` 现在必须同时产出并导出
`snd-soc-spdif-tx.ko`、`snd-soc-aw882xx.ko` 和 radio 闭包到
`out/stable-v2-drivers/modules/`；Arch rootfs 构建会校验这些文件，不再允许
“service 已安装但模块缺失”的假成功镜像。

## 亮度

KTZ8866 驱动每次亮度更新都会重新选择 I2C 控制模式（`BL_CFG1=0x52`），并对
`BL_EN`、LSB、MSB 三次写入逐一检查错误。这样即使 bootloader/PWM 或 DPMS 曾
改过芯片状态，sysfs 亮度写入也不会只改变缓存值而不改变 LED 输出。

面板源文件通过 `.scratch/apply-otm1901a.sh` 纳入 `scripts/build_kernel.sh`
的实际构建路径；该脚本已改为使用 `KERNEL_SRC`/`KBUILD_OUTPUT`，不再默默修改
历史 WSL 绝对路径下的另一份内核树。

2026-11-22 已在 WSL Ubuntu-22.04 的现有增量缓存上完成一次实际构建：
`/home/whyyds/matepad-linux-build-gravity-v1`。对象编译、Image 链接和
radio DTB 均完成，产物暂存于 `out/incremental-v23-wake/`；尚未刷机。

随后用 v22 已验证的 ramdisk、DTB、vbmeta 和 recovery 头组装了独立候选包
`out/arch-flash-arch-disp-v23-wake/`，前 32 MiB 已与 v22 基线逐字节核对；
仍未刷机，回退包为 `out/arch-flash-arch-disp-v22-pullup2/`。

音频也已做成同一基线上的 `out/arch-flash-arch-disp-v23-audio/`：initramfs
内含匹配 vermagic 的 `snd-soc-spdif-tx.ko`，并在 Arch handoff 前尝试加载
SPDIF 与 AW882xx；加载失败会写入 `/run/*-load.log`，不会阻断原有启动路径。


## v23-audio4 / v23-audio5 回归记录（2026-11-22）

- 两个候选包都会在刷入后反复重启，无法稳定进入 Linux；串口只短暂枚举，随后回到 Fastboot/recovery。
- v23-audio4 直接把 `pri_mi2s_active/data0-pins` 的 GPIO139 改成普通 GPIO，破坏了音频/ADSP 初始化，触发 watchdog。
- v23-audio5 改为 overlay，仅给 KTZ8866 增加 GPIO139 独立 pinctrl 状态，但仍然触发无限重启，说明该路径不能在当前设备版本上继续尝试。
- 已停止使用上述候选；恢复目标为已验证可进入 Linux 的 `out/arch-flash-arch-disp-v23-audio2/`。

## v23-rt8555 正确亮度修复（2026-11-23）

`v23-audio2` 已作为唯一显示/音频基线保留。后续诊断确认亮度芯片不是
KTZ8866，而是两路 RT8555（I²C-11 与 I²C-2，均为地址 `0x31`）。因此
不能继续抢占 GPIO139，也不能修改 `pri_mi2s_active/data0-pins`。

新候选 `out/arch-flash-arch-disp-v23-rt8555/` 只做以下修复：

- 从两个 GENI I²C 节点移除未配置的 QUP ICC 属性，启用 I²C-2 并设为 400 kHz；
- 禁用无应答的 KTZ8866 DT 节点但保留 panel 使用的 phandle；
- 两组 I²C 默认 pin 状态改为 8 mA + pull-up；
- initramfs 移除旧的 `mrr_backlight_bus.ko`，换成与 v23 内核
  `7.2.0-g9814fb2a88ea-dirty` 精确匹配的配对 `mrr_rt8555.ko`。

Image 与 `v23-audio2` 同哈希，音频/面板/睡眠代码均未改动。驱动写入两颗
RT8555 后读回校验，已知真机验证路径为 `74 -> 37 -> 74`。候选包已完成
FIT、DTB、ramdisk、vermagic 和前 32 MiB 回退头校验；本次因设备未在 USB
上重新枚举（`fastboot devices` 为空、`COM27` 不存在）尚未刷入。

## v9e 音频加载导致桌面不启动（2026-11-23）

`arch-disp-v23-rt8555-v9e-autoload` 使用 v9e Image + v23 RT8555 DTB，
但在 `/init` 中同步执行 `/bin/load-v90-audio`。该 loader 在 q6/remoteproc
某一步 `insmod` 卡住时，会阻止 `mrr-start-arch`、systemd 和串口 getty，
表现为“没有桌面、串口也没有”，但 USB 串口设备可能仍短暂枚举。

已在 `scripts/package-v23-rt8555.sh` 修复：音频闭包改为后台启动，最多等待
`AUDIO_LOAD_TIMEOUT`（默认 30 秒）；超时终止 loader 并继续桌面 handoff，
同时将 `audio-load.log` 和 `audio-load.rc` 保存到 Arch 的 `/var/log`。
新候选为 `out/arch-flash-arch-disp-v23-rt8555-v9e-async2/`，已完成 init
语法、模块闭包、FIT 和前 32 MiB 校验，当前设备仍停在 fastboot，尚未刷入。

后续实机验证表明 async 仍不能作为修复：设备依旧无法进入桌面，说明冲突
发生在旧 v9e/v102 音频闭包本身与 v23 DTB/启动时序的组合，而不只是 PID 1
等待问题。打包脚本现已改为 `AUTOLOAD_AUDIO=0` 默认不注入该闭包；新的安全
恢复候选为 `out/arch-flash-arch-disp-v23-rt8555-v9e-safe/`，其 initramfs
保留 `load-v90-audio` 文件供后续手动实验，但 `/init` 不会自动调用它。
