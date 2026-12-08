# MRR-W29 双系统启动方案审查

更新时间：2026-11-13

## 结论

当前 v61 的“boot 分区常驻 UEFI，SimpleInit 菜单直接加载
`/stockboot.img`”不能作为 MRR-W29 的 HarmonyOS 启动方案。照片中的
`SimpleInitMain.dll` 同步异常/递归异常正是这条路径的结果，不是
userdata、GPU 或音频驱动引起的。

HarmonyOS 必须由原厂 ABL 启动。可交付的双系统方案应改为：

1. 原厂 `boot`、`boot` 对应的 ABL 链和 HarmonyOS 分区保持原样；
2. U-Boot（或等价的 MRR 专用启动菜单）放到 `recovery`；
3. Linux FIT 放到 recovery 镜像预留的载荷区（或另一个经过容量核对的
   Linux 分区），不解析 Android boot；
4. 菜单的 HarmonyOS 项只清除 `misc` 中的 BCB `command`，然后复位；
5. ABL 看到空的 command 后按原厂流程启动 HarmonyOS；
6. 在 HarmonyOS 中执行 `adb reboot recovery`，重新进入菜单选择 Linux。

这与 `CoWave-Fall/linux-on-arm-matepad11` 的实机方案一致。它比在
SimpleInit 中添加更多 Android 参数可靠，也不需要把原厂 boot 写回再刷回
UEFI。

## 当前报错为什么只在永久版出现

SimpleInit 的 `src/linux-boot/aboot.c` 只解析 Android boot image，提取
kernel、ramdisk 和 cmdline；`src/linux-boot/arm.c` 在 ARM64 跳转前明确保留
`FIXME: cannot boot qualcomm android kernel now`。它不会调用华为/高通 ABL，
也不会完成 vendor handoff、TrustZone 初始化、boot reason 处理或 HarmonyOS
所需的安全世界交接。

因此当前 v61 的配置：

```text
boot.configs.harmonyos.mode = "linux"
boot.configs.harmonyos.extra.abootimg = "@esp:/stockboot.img"
boot.configs.harmonyos.extra.use_uefi = false
```

实际含义是“把 HarmonyOS 的 Android kernel 当作普通 Linux kernel 直接跳转”，
不是 Android 链式启动。跳转后异常地址落在 SimpleInit/帧缓冲附近，异常处理
再次访问损坏的栈或页表，于是出现照片中的 `Recursive exception`。

原始回退版本没有这个错误，是因为原厂 boot 由 ABL 正常启动；旧 AutoReturn
版本看似支持“菜单返回 HarmonyOS”，本质上也是先把原厂 boot 写回分区，再让
下一次复位由 ABL 启动，并没有实现 SimpleInit 到 HarmonyOS 的直接跳转。

## MRR-W29 分区证据

来自本机救砖包的 `rawprogram0.xml`/`rawprogram4.xml`：

| 分区 | 起始扇区 | 大小（4 KiB 扇区） | 用途 |
|---|---:|---:|---|
| `misc` | 9480 | 512 | Android BCB，必须保留原有内容，只清 `command` |
| `reserved3` | 88320 | 6144 | 24 MiB，适合小型引导载荷；当前完整 Linux FIT 需另放置 |
| `recovery` | 146688 | 24576 | 96 MiB，适合放启动菜单 |
| `recovery_vbmeta` | 187392 | 256 | 1 MiB，需与 recovery 的 AVB 策略匹配 |
| `patch` | 188928 | 65536 | 256 MiB，当前项目的 ESP/诊断载荷 |
| `boot` | 67334（物理分区 4） | 24576 | 原厂 HarmonyOS 启动链，方案中不再覆盖 |

原厂 `recovery.img` 是 Android boot header v2、96 MiB；原厂
`recovery_vbmeta.img` 为 AVB 1.0，当前救砖包显示 flags=0，且带有
`recovery`/`recovery_ramdisk`/`recovery_vendor` 链接描述。因此不能直接拿
救砖包中的 recovery 当作当前系统的最终输入，必须先从当前设备读取
`recovery`、`recovery_vbmeta` 和 `misc`，再按当前版本重新封装并离线验证。

## 参考项目对比

GitHub stars 只能作为粗略活跃度指标，不能等同于真实用户数：

| 项目 | stars（本次查询） | 是否真正双系统 | 对 MRR-W29 的价值 |
|---|---:|---|---|
| [Huabin1010/dagu-mainline-linux](https://github.com/Huabin1010/dagu-mainline-linux) | 12 | 主要是 A/B/救援链，不是同一菜单方案 | Linux 启动链隔离经验 |
| [lertian/matepad-linxu-win](https://github.com/lertian/matepad-linxu-win) | 3 | 面向 MatePad，但当前永久 UEFI 试验会误走 Android kernel | 硬件资料与现有 MRR 工作基线 |
| [CoWave-Fall/linux-on-arm-matepad11](https://github.com/CoWave-Fall/linux-on-arm-matepad11) | 1 | 是，U-Boot in recovery + BCB | 启动切换逻辑最匹配本项目 |

因此“使用人数最多”的 Dagu 不能直接搬来；对双系统切换而言，MatePad 11
项目的 recovery/U-Boot/BCB 方案才是正确参考。

## 下一版必须满足的门槛

下一版不再修改或覆盖 HarmonyOS `boot`，也不再提供“SimpleInit 直接启动
HarmonyOS”菜单项。构建前必须完成以下只读检查：

- 从当前设备读取并保存 `recovery`、`recovery_vbmeta`、`misc`，记录 SHA-256；
- 用当前 recovery 的 ramdisk、DTB、`recovery_dtbo` 封装 MRR-W29 专用 U-Boot；
- 对 recovery 做 Android header、容量、DTB 和 AVB 检查；
- 对 recovery_vbmeta 明确选择“保留当前验证”或“解锁设备允许的禁验策略”，
  不能把救砖包的 vbmeta 盲目套用；
- 先核对 Linux FIT 的真实压缩后大小；本项目现有未压缩 Image + initramfs
  明显超过 24 MiB，不能未经压缩直接塞进 `reserved3`；
- 在离线仿真中验证：`Linux` 从 recovery 载荷区（或明确容量足够的分区）读取，
  `HarmonyOS` 清 BCB 后 reset，
  `fastboot` 进入 fastboot；
- 只有上述检查全部通过，才进行一次 recovery/recovery_vbmeta 刷写测试。

## 切换体验的现实边界

该方案能实现可靠双系统，但不是每次从完全关机都强制显示菜单：

- 从 HarmonyOS 进入 Linux：`adb reboot recovery`，菜单默认启动 Linux；
- 从 Linux 进入 HarmonyOS：菜单清 BCB 后 reset，ABL 启动 HarmonyOS；
- 从 HarmonyOS 再次进入菜单：再次执行 `adb reboot recovery`；
- 菜单提供 fastboot 和 reset 救援项。

若要求每次上电无条件出现菜单，就需要改动 ABL/启动原因策略，而不是继续
修改 SimpleInit；这会显著扩大风险，不属于当前安全的第一版双系统实现。

## 2026-11-13 当前设备只读回读

设备 `UDT6R21714000933` 进入 9008 后，只读取得：

| 文件 | 大小 | SHA-256 |
|---|---:|---|
| `out/dualboot-readback/recovery-current.img` | 96 MiB | `244e8d085697b10796bfea6502ea5e1494e546bde165258c26b835800c9b627c` |
| `out/dualboot-readback/recovery_vbmeta-current.img` | 1 MiB | `3dad70fb1552c27ddb16c6317f1717c79caa9a868b7c2fae4b8b63e5f4b368ec` |
| `out/dualboot-readback/misc-current.img` | 2 MiB | `1250edbfe625d4beaa6c02c0d9c79211864e48fccd4757a90a5059914164d3fe` |

当前 recovery 的实际参数为 Android header v2、4096 字节页、kernel
22,254,213 字节、ramdisk 519,986 字节、DTB 1,664,243 字节；它与救砖包
中的 recovery（kernel 21,998,808 字节）不同，因此不能混用。当前
`recovery_vbmeta` 的 AVB flags 为 0，并带 recovery/recovery_ramdisk/
recovery_vendor/dtbo 链接描述；下一版必须先验证解锁设备对 recovery
自定义 vbmeta 的接受方式。

`misc-current.img` 开头为 `boot-erecovery`，说明当前设备的 BCB 仍有
厂商 recovery 启动请求。后续菜单必须只按 BCB 结构清除 command，不得
把整个 misc 擦零或覆盖救砖包 misc。

## 2026-11-13 离线构建结果

已针对 MRR-W29 新增 `uboot/mrr-w29.dts`、`uboot/mrr-w29.env` 和
`uboot/mrr-w29_defconfig`，并成功构建 U-Boot。板级参数使用本机已确认的
`board-id=0x2070`、UART6、1600x2560 framebuffer 和 6 GiB 内存图。

Linux FIT 使用现有稳定桌面载荷（内核、initramfs、无线 DTB），大小为
33,360,720 字节，放在 recovery 分区偏移 `0x04000000`（64 MiB）。菜单
从 recovery 分区读取该 FIT，避免 24 MiB 的 reserved3 容量限制。HarmonyOS
项只执行 `bcb clear command` 后 reset，绝不直接解析或跳转 stock boot。

输出目录：`out/dualboot-mrr-w29/`

- `u-boot-mrr-w29.bin`：MRR-W29 U-Boot；
- `recovery-mrr-w29.img`：96 MiB recovery 镜像，内含 U-Boot 和 Linux FIT；
- `recovery_vbmeta-mrr-w29-unlocked.img`：仅针对已解锁设备的 flags=2 vbmeta；
- `scripts/flash-dualboot-recovery-mrr-w29.ps1`：默认只做设备和文件检查，只有
  显式传入 `-ConfirmFlash` 才写 recovery/recovery_vbmeta，boot、patch、misc
  和 userdata 不会被写入。

离线检查已确认：Android boot header v2/4096 页、recovery 96 MiB、U-Boot
gzip kernel、FIT 三个 hash、Linux FIT 位于 recovery 64 MiB 偏移，以及菜单中
`Boot Linux (recovery FIT)`、`Boot HarmonyOS (stock ABL)`、Fastboot、Reset
四个项目均存在。当前尚未对真机执行写入。

## no-return UEFI 的显式鸿蒙入口

在不重新启用 `AutoReturnDxe` 的前提下，no-return 构建增加了一个仅由用户
选择触发的 FV UEFI 应用 `MrrHarmonyApp`。它不解析或跳转 HarmonyOS
kernel，而是校验 ESP 中完整的 `stockboot.img`，逐块恢复到 GPT `boot`
分区并逐块回读校验，随后 `ResetSystem`，把启动交还给华为 ABL。这样
保留了关闭自动回退所需的内存布局，同时补上了菜单中的“进入鸿蒙”动作；
它不会在 ReadyToBoot、计时器或 BlockIO 通知中自动写盘。

