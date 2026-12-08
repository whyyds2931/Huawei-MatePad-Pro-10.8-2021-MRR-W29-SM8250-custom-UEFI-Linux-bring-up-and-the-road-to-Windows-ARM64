# MRR-W29 consolidated v8 实机整合结果（2026-11-29）

## 当前结论

当前真机运行 `out/arch-flash-consolidated-v8-audio-dual-backlight/`。
本版已从“刷 super 后没有端口、进不了桌面”的状态恢复，并同步保留当前
相机线内核、Arch 根镜像、触摸、音频、麦克风、双背光及 USB 串口。

只刷了 `recovery_vbmeta` 和 `recovery`，最后执行
`fastboot reboot recovery`。没有刷 `super`，没有格式化或覆盖 userdata，
没有写 patch 分区。

产物：

| 文件 | SHA-256 |
| --- | --- |
| `recovery-consolidated-v8-audio-dual-backlight.img` | `b1ad5482e9da5bd5aaa6e1cf6b4ad74b417ed3d91027cdf80d347f436df5b271` |
| `recovery_vbmeta-consolidated-v8-audio-dual-backlight-unlocked.img` | `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58` |

构建脚本：`scripts/build-consolidated-v8-audio-dual-backlight.py`。

## 两个连续阻塞点

### 1. USB 调试端口消失

最小 initramfs 日志显示 DWC3 没有完成 probe：

```text
UDC: ttyGS0: absent
a600000.usb dwc3: failed to initialize core
g_serial: couldn't find an available UDC
```

v6 先恢复相机时代已验证的 USB2 peripheral 拓扑：UTMI pipe clock、
DWC3 `0xcd00` 寄存器窗口、USB2 PHY、`dr_mode=peripheral`、删除
role-switch graph，并暂时禁用 PM8150B Type-C 控制器。实机确认：

```text
/sys/class/udc/a600000.usb
state=configured
current_speed=high-speed
/dev/ttyGS0 present
Windows COM27 present
```

这只是当前调试通道基线。Type-C role-switch、OTG、快充仍需后续在不丢
COM27 的前提下重新兼容，不能把 disabled 当最终 Type-C 方案。

### 2. 有端口但仍进不了 Arch

USB 恢复后，系统停在 initramfs。`/run/arch-failure.txt` 和内核日志显示：

```text
userdata read-write mount failed
MRR append journal failed -117
MRR userdata build_curseg failed: -117
```

整合包从旧 ramdisk 重新带回了 5,442,864 字节的旧
`f2fs_mrr_userdata.ko`。正确 r9 模块为 822,296 字节，SHA-256：

```text
6220b1ace290a1d34a2a9145fcaa46370ad3e26e54cc7c675ff49f2b959c463e
```

r9 先在 v6 真机 RAM 中连续两次完成 `/dev/sda41` 读写挂载/卸载，之后才
固化进 v7。v8 保留同一 r9。当前启动日志：

```text
MRR append: no append blocks, relying on roll-forward
MRR userdata curseg restored nat=37 sit=6
Mounted with checkpoint version = 553ffbd0
```

PID 1 为 `systemd`，根目录为 `/dev/loop0 ext4 rw`，即 userdata 内的
`arch-root.img`，不是 initramfs 假桌面。

## v7 到 v8：音频与背光冲突的真正修复

v3 曾为了启用 KTZ8866，把 `/sound/pinctrl-0` 从 Primary 组 `0x102`
换成 Tertiary 组 `0x137`，但 CPU DAI 仍是 Primary TDM `0x104 0x18`。
这形成明确错配。v7 播放时四颗 AW88262 全部 `start failed`。

同时，项目已有真机证据确认面板背光是两颗 RT8555（I2C-2 和 I2C-11，
地址均为 `0x31`），不是 DT 中的 KTZ8866。KTZ8866 的 2047 级 sysfs
上限不能作为它是真实背光硬件的证据。

v8 只做三项修正：

1. `/sound/pinctrl-0`: `0x137` 恢复为已验证的 Primary `0x102`；
2. `backlight@11`（KTZ8866）恢复为 `disabled`；
3. initramfs 的 `bin/mrr-start-backlight` 恢复 v2 的双 RT8555 同步脚本。

v8 内核与 v7 字节完全一致：

```text
kernel SHA-256 7947b4caa0f532c1fbe6ece12e786550baadb7c05e17d785b9eecdc6788f3c7b
```

v8 相对 v7 的 initramfs 960 个条目中只变化一个：

```text
bin/mrr-start-backlight 1143 -> 838 bytes
```

F2FS r9 哈希在构建中再次提取校验，没有退回旧模块。

## 实机验收

- Arch：PID 1 `systemd`，`/dev/loop0 ext4 rw`；
- userdata：F2FS r9 正常恢复 curseg 并读写挂载；
- 桌面：KWin Wayland、Plasma 正常运行；
- 触摸：GT7382 `event3` 存在；
- USB 串口：UDC `configured`、`high-speed`、COM27 正常；
- 背光：`mrr_rt8555: paired RT8555 backlight registered`，范围 `0..910`；
- 音频 DT：pinctrl `0x102`，CPU DAI `0x104 0x18`；
- AFE：Primary TDM `DEVICE_START ret=0 port=0x9000`；
- SmartPA：四颗 `3-0030..3-0033` 全部 `start success`；
- 桌面音频：默认 `mrr_speakers`，S16_LE，PCM `hw_ptr` 从 344159 推进到
  591359；本次启动累计 16 次 SmartPA success、0 次 failed；
- 麦克风节点：默认 `mrr_microphone` 仍存在；
- systemd：`running`，0 failed units。

实机日志：

- `logs/v8-final-boot-audio-backlight.txt`
- `logs/v8-pipewire-final.txt`
- `logs/v7-r9-live-mount.txt`
- `logs/v7-root-image-audit.txt`

## rootfs 侧清理

Arch 内两个旧 modules-load 条目会重复加载 initramfs 已经提供的
`qcom_refgen_regulator` 和 `fastrpc`，导致 systemd 误报失败；通用
`systemd-backlight@backlight:ktz8866-backlight` 又会与自定义背光桥冲突。
真机已做可恢复清理：

```text
/etc/modules-load.d/mrr-disabled/mrr-refgen.conf.disabled
/etc/modules-load.d/mrr-disabled/fastrpc.conf.disabled
/etc/systemd/system/systemd-backlight@backlight:ktz8866-backlight.service -> /dev/null
```

这三项在 Arch 根镜像中持久化，不属于 recovery 产物。清理后
`systemd-modules-load.service` active、`mrr-display-backlight.service` active，
系统由 degraded 恢复为 running。

## 解析器修复与打包约束

旧 ramdisk 使用了非标准 CPIO 结尾：`namesize=0` 的 header 后直接跟
`TRAILER!!!`。以下解析器已兼容该格式，并在输出时规范化为标准 trailer：

- `scripts/replace-initrd-module.py`
- `scripts/replace-initrd-file.py`
- `scripts/inspect-initramfs.py`

以后不得再从 mic4/camera 等旧包整块复制 ramdisk。必须从当前已验证包起底，
逐文件替换并用 `inspect-initramfs.py diff` 证明变化范围。

## 回滚与已作废中间版

- 当前回滚首选：本目录 v8 的 recovery + vbmeta；
- v7：USB/F2FS/Arch 正常，但继承 v3 的 Tertiary pinctrl + KTZ 错误组合，
  扬声器 SmartPA 失败，不应作为日常版本；
- v6：USB 端口恢复，但仍带旧 F2FS 模块，只适合作为诊断证据；
- 不要刷 super，不要普通 `fastboot reboot`，必须 `fastboot reboot recovery`。
