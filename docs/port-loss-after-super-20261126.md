# super 刷写后“端口丢失”诊断（2026-11-26）

## 现场证据

- Windows 曾枚举 `USB\VID_12D1&PID_107E`，接口为 **MTP + ADB**，没有 COM。
- ADB 读取到的是 HarmonyOS：`Linux localhost 4.19.157-perf+`、
  `sys.boot_completed=1`、`ro.build.version.emui=EmotionUI_15.0.0`，
  USB 配置为 `hisuite,mtp,mass_storage,adb`。
- 因而当时没有启动项目的 Linux FIT，Linux 的 `g_serial`/`ttyGS0` 不可能出现；
  这不是 Windows 串口驱动或 `serial-getty` 单独失效。
- 从 HarmonyOS 执行 `adb reboot bootloader` 可进入 fastboot，说明硬件和
  bootloader 通道正常。
- 执行 `fastboot reboot recovery` 后设备从 USB 总线完全消失，既无 fastboot、
  ADB/MTP，也无 COM。这说明 recovery/FIT 没有完成启动，或启动后在早期阶段
  没有创建 USB gadget；尚不能把它归因于 `ttyGS0` 服务本身。
- 随后已通过 ADB 自动进入 fastboot，并按 `scripts/flash-smp2p13.ps1` 的完整
  校验刷回 `mic4-smp2p13` 的 recovery 与 recovery_vbmeta；两个分区均返回
  `OKAY`，再次 `fastboot reboot recovery` 后仍无任何 USB 枚举。由此排除了“当前
  recovery 文件未刷入”这一简单原因，问题更靠近 super/userdata 改写后的启动
  前置条件或更早的内核/设备树阶段。
- 已构建并刷入 `out/port-priority/` 候选：仅把 DWC3 改为固定 USB2
  `peripheral`、移除 `usb-role-switch`，内核、initramfs、recovery 前 32 MiB
  和 userdata 均未改动；FIT 内核/ramdisk/DTB hash 全部匹配。该候选刷后仍未在
  约 80 秒内枚举 COM/ADB/fastboot，说明端口优先级不是唯一阻塞点，问题发生在
  USB gadget 之前（更像 recovery FIT/内核早期启动或 super 相关启动门控）。

## 当前结论

端口丢失的首要原因是 **super 刷写后的启动链没有稳定进入 Linux FIT**：
设备会回到 HarmonyOS（只出现 MTP+ADB），而走 recovery 时又没有留下可用的
USB 诊断通道。应先恢复并验证已知正常的 `mic4-smp2p13` recovery +
`recovery_vbmeta`，再检查 userdata UUID/挂载；不能先改串口服务或禁用 SLPI。

## 下一步（需要设备重新进入 fastboot）

1. 通过实体按键进入 fastboot（当前没有软件控制通道）。
2. 只刷已验证的 `out/mic4-smp2p13/recovery-mic4-smp2p13.img` 和对应
   `recovery_vbmeta-mic4-smp2p13-unlocked.img`。
3. 使用 `fastboot reboot recovery`，等待 COM/`ttyGS0` 或 ADB 出现。
4. 若仍无端口，再从 recovery 的串口/早期日志判断是 userdata UUID、F2FS
   挂载还是 USB role/gadget 初始化失败。

不应刷 `out/restore/restore-boot.img.BROKEN-DO-NOT-FLASH`，也不应对 active
`qcom,pmic-typec` 做 unbind。
