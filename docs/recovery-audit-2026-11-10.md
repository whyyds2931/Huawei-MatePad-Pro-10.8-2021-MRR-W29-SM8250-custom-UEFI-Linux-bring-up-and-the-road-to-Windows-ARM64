# 2026-11-10：回退审查与第二版测试包

此记录优先于 README 和旧移植笔记中的“已验证自动回退”描述。

## 真机确认

- ADB：MRR-W29 / kona，HarmonyOS `4.2.0.213(C00E100)`，`sys.boot_completed=1`。
- 恢复出厂后已正常进入桌面；`wm size` 返回 `1600x2560`。
- 系统没有可用的 su；shell 无法读取原始分区和 live FDT。
- `adb reboot edl` 仅正常重启；Fastboot 不支持 `fetch`。
- `fastboot oem edl` 成功进入 9008。已用现有 MRR_devprg.mbn 读取 GPT 和分区。
- 写入前完整备份位于 `out/preflash-v2/`，含 boot、patch、dtbo、vbmeta 和 SHA-256 清单。

当前正常开机的完整 boot（96 MiB）：
`fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`。

旧 `out/boot-stock.img`：
`0e4fece948d08ad43751011067ceb202feb819b3f513140d205ef6b0e494c2bd`。
两者不同；不得再将旧文件称为当前可启动系统的相同镜像。

## 确认存在的缺陷

1. 原自动回退仅写 24 MiB，未覆盖 96 MiB 分区末尾的 AVB footer。
2. Linux DTB 与实际 EDK2 DSC 都残留 1800x2880；真机为 1600x2560。
3. ESP 配置 `panic=10` 会在 panic 后自动重启；PID 1 直接 exec shell，EOF/exit 会终止 init。
4. Linux DTB 把 Huawei 的 rainbow 内存区域当成 ramoops 使用；已保留该区及相邻 bootfail 区，停止向其中写 Linux pstore。
5. 禁用 SM8250 interconnect 驱动却保留 UFS/USB/UART 的消费者引用，会造成依赖提供方缺失；诊断配置已删除这些引用，仍依赖固件带宽投票，未宣称稳定可用。
6. EDK2 工程的 ABL 兼容 DTB 实为另一平板模板（board-id 0x34）。新打包器保留本次 stock boot 的完整 DTB 区，Linux DTB 仅放入 ESP。

这些是确认存在的问题，不等于已证明此前 Android 无限重启的唯一原因。禁用 CONFIG_WATCHDOG 也不能关闭固件已经启动的硬件 watchdog。

## v2 分区内布局

| 内容 | patch 内偏移 | 大小 |
| --- | --- | --- |
| FAT ESP | 0 | 64 MiB |
| `STOCKB02!` 标记 | 64 MiB | 9 字节 |
| 当前完整 boot 备份 | 64 MiB + 9 | 96 MiB |
| UEFI 截图 | 192 MiB | 4 KiB 头 + 1600×2560×4 |
| UEFI 诊断 | 208 MiB | 4 KiB |

v2 驱动拒绝 v1 标记，只按 GPT 名称、预期偏移及分区边界定位写入目标。
回写后 FlushBlocks，再逐字节核对完整 96 MiB；回退失败时定时器不再自动重启。
此机制仍需真机验证，不能防止回写途中断电，也不能证明当前 Android 与任意旧 boot 兼容。

## 构建与验证

主线树使用 `7.2.0`，提交 `71f4068cb254730bcf334cde9bdd6ca183e4fcd0`。
WSL 源码和中间产物放在 ext4，避免 NTFS 大小写冲突。输出隔离到 `out/candidate-v2/`。

```bash
OUT="$PWD/out/candidate-v2" JOBS=8 ./scripts/build_kernel.sh
OUT="$PWD/out/candidate-v2" ./scripts/make-initramfs.sh
OUT="$PWD/out/candidate-v2" ./scripts/pack-esp.sh
OUT="$PWD/out/candidate-v2" ./scripts/verify-payload.sh
OUT="$PWD/out/candidate-v2" ./scripts/build_uefi.sh "$PWD/out/preflash-v2/boot.img"
./scripts/pack-patch.sh out/candidate-v2/mrr-w29-esp.img out/preflash-v2/boot.img out/candidate-v2/mrr-w29-patch-v2.img
python3 -m unittest discover -s tests -v
```

不要混用旧 `out/boot-mrr-w29.img` 或 `out/mrr-w29-patch.img`。新包必须与本次备份、v2 UEFI 同套使用。
离线编译和校验通过只意味着可以进入受控测试，不能当作 Linux 已在真机启动的证据。

## 本轮实际写入与待确认状态

2026-11-10 14:36–14:41（北京时间）：

- 经用户明确授权，EDL 仅写入 `patch`，随后完整回读 256 MiB。
- 候选文件与回读 SHA-256 相同：`360186f0e03023e65043574f6d5a5285a5d1766d4ccf2b10c5ce02e7209ad049`。
- 此时尚未写入候选 UEFI boot，也未运行 Linux；本轮 `boot` 未改动。
- EDL reset 后电脑枚举到 `12d1:107d` 文件传输接口，但 ADB/Fastboot 暂不可用。USB 枚举不等于已经进入桌面，正在等待用户确认画面与调试状态。
- 原厂 `patch` 包含 EROFS 文件系统；当前 stock DTB 的 fstab 将该分区只读挂到 `/patch_hw`，带 `wait,nofail,avb_keys=/patch_avb_key`。不能将它视为空闲分区；`nofail` 也不能证明其内容缺失不影响后续系统服务。
- 如此阶段 Android 无法启动，应先恢复 `out/preflash-v2/patch.img` 并核对完整回读，不能把问题归因于尚未启动的新内核。

当前系统对应的 patch 备份 SHA-256：
`1ac3cf5cdb76b7afef3ca4051101994b3cef8342309f1df6361f5094f14598a9`。
仅恢复 boot 不等于恢复了全部本轮改动。正常系统回退还需恢复原厂 patch。

## 第一轮 v2 真机结果与完整回退

- 用户确认改写 patch 后原系统进入桌面；ADB 再次确认 `sys.boot_completed=1`。
- Fastboot 临时启动候选镜像与完整原厂镜像，均返回 `Failed to load/authenticate boot image: Load Error`；此路径不能作为此次可用的测试方式。
- 14:48（北京时间）经既有授权执行 `fastboot flash boot out/candidate-v2/boot-uefi-v2.img`，工具返回成功。重启后用户确认出现 SimpleInit，且存在 Linux 启动项；选择后黑屏/卡住。
- 重新进入 Fastboot/EDL 后读回 `boot-after-test.img` 和 `patch-after-test.img`。完整 boot SHA-256 与本次原厂备份一致。这是本轮完整 96 MiB 自动回写的独立校验证据，不仅是驱动的自报状态。
- 诊断记录有入口、定位、完整回写、截图、ReadyToBoot 完成，无失败状态。ReadyToBoot 也可能由 BDS 在启动 SimpleInit 之前触发；本次截图仍是 UEFI 启动画面，因此该记录不能证明 Linux 交接或内核执行成功。
- 原厂 patch 已另行恢复，完整回读 `patch-restored-readback.img` 的 SHA-256 与本次备份一致。用户确认回到桌面，ADB 再次读到启动完成。
- 本轮未格式化用户数据，未写 dtbo、vbmeta 或引导加载器分区。

## v3 修正：启动协议不匹配

检查实际构建配置发现 `CONFIG_EFI` 被关闭，而 SimpleInit 的 Linux 加载器默认 `use_uefi=true`，通过 `LoadImage`/`StartImage` 启动 PE/COFF 内核。旧 fragment 关于“ABL 直接启动 Linux”的注释不适用于当前 ABL → EDK2 → SimpleInit → Linux 路径。

- 启用 EFI、EFI Stub、EFI early console；保持 KVM 禁用。
- ESP 明确指定 UEFI 启动，增加 `earlycon=efifb keep_bootcon efi=debug`。
- 启用 `@esp:/simpleinit.log` 持久日志（实现逐条 flush），用于定位失败是否在 LoadImage、StartImage 或更晚。
- 离线检查增加 MZ、PE/COFF、AArch64、PE32+ 与 EFI application 类型检查，防止再次给 UEFI 加载器提交裸 Image。
- v3 产物隔离至 `out/candidate-v3/`，沿用本轮已验证回写的 v2 UEFI 与分区布局。仍需新一轮真机验证，不能把静态修正视作黑屏已解决。

v3 编译已成功。新预检拒绝旧 v2 裸 Image（missing MZ），通过 v3 的 EFI 格式与 ESP 实际内容校验。内核 SHA-256 为 `10c003c3462d5c96c1d6198a88b18244d37d3a4ca72e783172ce4797acdfb255`；完整校验清单在 `out/candidate-v3/sha256.json`。

15:07（北京时间），Fastboot 对 v3 patch（256 MiB）与同一 v2 UEFI boot（8,200,192 字节）均返回写入成功，随后重启。此为第二轮测试开始，不代表已经启动 Linux，也不能沿用第一轮的 boot 回读结果作为本轮的回退证明。待取得画面/日志后更新本节。

### v3 结果 / v4 参数隔离

用户报告滚动文字后黑屏。`out/candidate-v3/simpleinit.log` 确认选中配置、加载新 Image/DTB/initramfs、EFI `LoadImage` 成功并执行到 `start kernel image...`；没有返回错误记录，但尚无 Linux shell 或 Linux printk 的独立证据。

日志暴露另一个问题：SimpleInit 默认从原厂 FDT 追加 Android 命令行，含 `console=NULL loglevel=0` 和 `earlycon=msm_geni_serial,0xa90000`。最终字符串远超加载器 `CHAR16 cmdline[512]` 缓冲区，代码没有检查 `AsciiStrToUnicodeStrS` 的返回值。v4 在 ESP 配置启用 `skip_kernel_fdt_cmdline=true`，仅使用短的 Linux 专用参数；内核与 UEFI 保持 v3 相同。v4 已通过打包和预检。

v3 结束后完整读回 boot，SHA-256 再次等于本次原厂备份；原厂 patch 也另行恢复并完整回读一致。用户确认回到桌面并重新授权 ADB。

### v4 结果 / v5 固件显示资源实验

第三轮 v4 日志确认最终命令行只有专用 Linux 参数，不再追加 Android 参数，仍执行到 `start kernel image...`。用户仍报告滚动后黑屏。此结果说明参数继承并非黑屏的唯一原因，尚不能宣称 Linux 已完成启动。

本轮 boot 完整回读再次与原厂备份一致；恢复原厂 patch 并回读一致后，用户确认正常进入桌面。

v5 保持相同内核、DTB、initramfs 与 UEFI，仅加入 `clk_ignore_unused pd_ignore_unused regulator_ignore_unused consoleblank=0 initcall_debug`，验证禁用主线面板驱动时固件显示资源是否因无消费者被关断。已经在当前内核源码确认三个 ignore_unused 参数存在。这是诊断配置，不是最终电源管理方案，尚未证实该假设。

15:22（北京时间）已通过 Fastboot 写入 v5 patch 和同一 UEFI boot 并重启。此后主机尚未检测到 ADB/Fastboot/USB 串口，正在等待用户报告画面。尚未读取本轮测试后的 boot/patch，不能把前三轮的自动回写验证当成本轮已恢复的证明。下一步如仍黑屏，需用户用按键进入 Fastboot，再读取本轮日志、独立核对 boot、恢复原厂 patch 并验证系统启动。

### v5 照片取证：已进入 Linux 用户空间，随后黑屏

用户提供 15:22–15:24 的连续照片，关键原图已保存至 `out/candidate-v5/photos/`：

- `MVIMG_20261110_152241.jpg`：EFI stub 已执行 `Exiting boot services...`。
- `MVIMG_20261110_152300.jpg`：Linux 版本、机器型号、PSCI 和 EFI 内存信息。证明已执行 Linux 内核，而非仅加载器日志。
- `MVIMG_20261110_152441.jpg`：约 60.9 秒处 `Run /init as init process`、`MRR-W29 Linux bring-up initramfs`、shell `~ #`；约 61.5 秒后 UFS 返回成功，三星 KLUDG4UHDB-B2D1 存储和 sda/sdb/sdc 等设备被枚举。这不等于已验证文件系统读写或可交互控制。
- 同图中 USB、Type-C、显示时钟有反复的 `-517`（延迟探测）。shell 的 `can't access tty; job control turned off` 表示无控制终端，不等于 PID 1 崩溃。
- `MVIMG_20261110_152327.jpg`：显示内存保留失败，以及另一个重叠的 `splash_region`。源码确认 SimpleInit 默认 update_splash 会为已有板级 cont-splash 保留区再创建节点。

用户报告最终黑屏，后来看到原系统；之后补充没有看清过程。因此重启的准确时刻、是否 watchdog 触发尚未证实，不应把该反馈当作确定的复位原因。

v5 已结束：EDL 独立读回的完整 boot 再次与本次原厂备份一致；原厂 patch 另行恢复、完整回读一致。重新插线后 ADB 确认 `sys.boot_completed=1`。

### v6：运行稳定性与日志通道

- 启用 QCOM_WDT、WATCHDOG_HANDLE_BOOT_ENABLED、WATCHDOG_SYSFS，OPEN_TIMEOUT=0。当前 qcom-wdt 源码会读取硬件启用状态，接管已经运行的 watchdog，再由核心持续喂狗；不在 initramfs 主动打开 /dev/watchdog。这是待验证的复位修复假设。
- 禁止 SimpleInit 更新 splash，保留板级保留区；framebuffer 映射长度改为真实 1600×2560×4，保留区仍沿用完整原厂显示分配。
- 诊断 DTS 暂停独立 dispcc 探测，USB 固定为 USB2 peripheral，移除角色切换及未完成 Type-C/SuperSpeed 依赖。没有启用主机 VBUS 供电。
- initramfs 增加 ttyGS0 getty 调试 shell，以及每 5 秒写入 /run 的 dmesg、devices_deferred、UDC 和 watchdog 状态；不挂载内部存储，不向内部磁盘写日志。
- 减少 efi=debug/initcall_debug 的逐项刷屏，保留 earlycon、keep_bootcon 和关键内核日志。
- 编译成功，10 项单元测试通过，实际 initramfs 的脚本语法、getty/串口启动器存在性以及 EFI/DTB/ESP 检查通过；仍需真机测试。

### v6 结果与恢复 / v7 日志保存

- 15:44:50（北京时间）Fastboot 写入 v6 patch 与沿用的 v2 UEFI boot；用户照片显示 shell、UFS 枚举，以及 `dwc3 a600000.usb: failed to enable ep0out`。照片保存在 `out/candidate-v6/photos/`。
- 用户确认数分钟一直保持画面，没有自行重启，随后手动进入 Fastboot。此证据支持本轮没有复现短时间自动重启，但不能据此认定全部稳定性问题已解决。shell 无控制终端的提示不是 panic。
- 本轮完整 boot 读回 SHA-256 等于当前原厂备份 `fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`。原厂 patch 已另行恢复，完整回读等于 `1ac3cf5cdb76b7afef3ca4051101994b3cef8342309f1df6361f5094f14598a9`。重启后 ADB 再次确认 `sys.boot_completed=1`。
- v7 沿用 v6 Image、DTB、UEFI，仅更改 initramfs：每 30 秒尝试保存运行日志，并向屏幕输出结果和 uptime。尚未修复 USB 错误，先建立不依赖 USB 的证据通道。
- 新 helper 只接受 GPT 名称、起始扇区、分区尺寸匹配的唯一 patch 分区，并验证测试 FAT 标签、扇区大小、64 MiB 文件系统边界、v2 标记及嵌入 boot 魔数；原厂 EROFS 被拒绝。只挂载测试 ESP，写完同步并卸载，不挂载 userdata。日志文件 `linux-diagnostic.txt`、`linux-uptime.txt` 将在测试后通过完整 patch 回读提取。
- BusyBox 下的只读 guard 测试覆盖正确镜像、各标记损坏、FAT 越界/短扇区计数、截断及非 FAT 镜像；连同已有测试共 14 项通过。此测试不替代真机的挂载、写入和回退验证。

16:01:30（北京时间）Fastboot 对 v7 patch 和同一 UEFI boot 均返回写入成功，已重启。patch SHA-256 为 `33b2f6195c4d9ee10947c56d44bf12d5c7eb0b689892b7d92e923ba073d697c1`，其余产物见 `out/candidate-v7/sha256.json`。实际打包的 init 与 helper 已提取检查。当前是 v7 测试状态；v6 的恢复校验不代表 v7 已恢复，下一次仍须读回本轮 boot/patch 并恢复原厂 patch。

### v7 早期 UEFI 异常：已手动恢复，转向 v8 诊断

- 用户提供 `MVIMG_20261110_160146.jpg`，显示 `Synchronous Exception`，以及 dump CPU 状态时递归异常。与 v6 的 Linux USB 错误不同。
- 实际读回的 boot SHA-256 为 `2b873e61b884cd1b6f91331733be542da3edd286f930fa0d820932159e71efb9`，不等于原厂内容。patch 没有 AUTORTN1 诊断，也没有 SimpleInit/Linux 日志。本轮不能依赖自动回写。
- 已手动恢复原厂完整 boot 和 patch，并分别完整回读，SHA-256 再次与 `out/preflash-v2/sha256.json` 一致，随后 reset。
- 用本地现有 FV、BootShim、原厂内容重新打包，结果与刷入 boot SHA-256 完全一致，确认本地调试符号对应本轮二进制。符号与调用栈保存在 `out/candidate-v7/uefi-symbols/`。
- ArmCpuDxe `+0x3c8c` 对应 `ReplaceTableEntry`，指令为从 SP+16 读取寄存器；其调用路径经过 `UpdateRegionMappingRecursive` 和 DxeCore `SetUefiImageProtectionAttributes` / `MemoryProtectionCpuArchProtocolNotify`。尚无 ESR/FAR/完整寄存器，不能断定具体是哪一项页表或栈映射错误。
- v8 只针对该路径增加板级 `PcdImageProtectionPolicy=0` 诊断绕过，保留 v7 的 Linux Image/DTB/initramfs。它关闭 UEFI 镜像的 RO/XP 权限设置，降低 UEFI 内存保护，不是生产修复；后续仍须解决早期页表/栈映射并重新启用。Android 安全分区、用户数据不在写入范围。

v7 恢复后 ADB 确认启动完成。v8 UEFI 已编译，AutoGen.h 确认实际 policy 为 0；正确重打包的 header v2 镜像包含当前原厂 ramdisk、DTB 和元数据，UEFI payload 6,006,186 字节，低于 6,110,000 字节限制。Linux 三个文件与 v7 逐字节一致。

16:10:04（北京时间）Fastboot 对 v8 patch、boot 写入及重启均返回成功。boot SHA-256 `9ba4cc2e8e0f08c192016f9b929479be57d6edb90c268583d497fe8c24c30a14`；patch `589194c3d6fd85cf78b8053ded2835c2ee3d8ad0cf8675e3fa1e56c1aea8fdab`。当前为 v8 待观测测试状态，尚未独立回读或恢复本轮分区。

### v8 结果与恢复 / v9 4K UFS 上的日志挂载

- 用户 16:10–16:12 照片确认本轮越过 UEFI 异常、进入 Linux /init 和 shell；这一次通过不能证明 UEFI 隐患彻底消除。
- 照片明确显示 `FAT-fs (sda30): logical sector size too small for device (logical sector size = 512)`，每 30 秒的日志保存尝试仍在运行。原因是 512 字节 FAT 不能直接挂载到逻辑扇区为 4096 字节的 UFS 分区，不是 Linux 未启动。USB 的 `failed to enable ep0out` 仍然存在。
- 本轮 boot 完整回读再次与当前原厂备份一致；原厂 patch 已另行恢复，完整回读 SHA-256 一致后 reset。照片、SimpleInit 日志和 UEFI 诊断保存在 `out/candidate-v8/`。
- v9 保留相同 UEFI、Linux Image/DTB，只修复 initramfs 的日志挂载方式。`diag-loop.c` 在验证块设备尺寸、FAT 参数、v2 标记后，以原子 LOOP_CONFIGURE 建立仅前 64 MiB、512 字节扇区的 loop 视图；再检查实际大小与扇区大小。只挂载此视图，卸载后解除映射，不向后面的完整 boot 备份提供文件系统写入路径。
- WSL 私有临时镜像集成测试复现了直接挂载 4K 设备失败，验证 loop 视图可挂载、日志写入后可提取且字节一致，64 MiB 之后哈希不变；普通文件与无效标记被拒绝。三项集成测试通过，另 14 项已有测试通过。AArch64 静态 helper 编译启用全部警告并视作错误；仍需真机验证。

v8 恢复后 ADB 再次确认 `sys.boot_completed=1`。v9 的实际 initramfs 已提取并比对 helper 脚本，确认附带静态 AArch64 可执行文件；ESP 预检通过。16:21:28（北京时间）Fastboot 写入 v9 patch、沿用的 v8 UEFI boot 并重启，工具均返回成功。patch SHA-256 为 `d60e81b8de48bc9ee92ae386ecb92f5a145dae7ccff9ef631a24a1ba952c4a8b`；完整清单在 `out/candidate-v9/sha256.json`。当前 v9 尚待用户观测，未回读、未恢复本轮分区。

### v9：真机持久日志成功 / v10 USB2 时钟选择

- 用户照片出现 `MRR diagnostic saved`。EDL 回读后已成功提取 `linux-diagnostic.txt`、`linux-uptime.txt` 和 `simpleinit.log` 到 `out/candidate-v9/`。
- uptime 快照为 34.88、65.01、95.14、125.41、155.54 秒，证明连续运行约 155 秒并持续写入存储；尚不能代表长时间稳定性或完整可用系统。
- watchdog0 为 qcom_wdt，但本轮状态 inactive、status 0；没有证据证明之前的重启确由 watchdog 或本轮正在靠喂狗维持。
- fb0 为 simpledrmdrmfb，UDC 状态 `not attached`。DWC3 `DEPCMD(0)=0x401`：SETEPCONFIG 的 CMDACT 位仍为 1；`GUSB2PHYCFG(0)=0x00102400` 的 SUSPHY/ENBLSLPM 均已清除。当前证据支持端点命令未完成，不能归因于 Windows 串口驱动。
- 设备树诊断配置关闭了 USB3 PHY，但遗漏 `qcom,select-utmi-as-pipe-clk`。当前内核的 qcom,dwc3 binding 和 dwc3-qcom-legacy 驱动明确将此属性用于没有 SSPHY 时改用 UTMI 时钟。v10 只补充这一属性，复用 v9 的 Image、UEFI、initramfs，重新编译 DTB 并通过实际 ESP 预检；待真机对比。
- v9 的完整 boot 回读与当前原厂备份一致；patch 内嵌的 96 MiB boot 备份也再次计算 SHA-256 一致。原厂 patch 另行恢复并完整回读一致，重启后 ADB 确认 `sys.boot_completed=1`。

16:31:48（北京时间）Fastboot 写入 v10 patch 和沿用的 v8 UEFI boot 并重启，均返回成功。patch SHA-256 `3f7e7dfac5ae95be010afae9e19aaa2c58fa49fbd126be9a431a1d2c60826c31`。当前为 v10 测试状态，本轮尚未读回、尚未恢复 patch。

### v10：USB 交互建立；后续减少恢复循环

- Windows 枚举 `USB\\VID_0525&PID_A4A7`，USB 串行设备 COM26。通过 pyserial 成功执行平板 Linux shell 命令，UDC 状态 `configured`、速率 `high-speed`。
- 已保存完整在线 dmesg；未出现本轮 `failed to enable ep0out`。新增 `scripts/serial-command.py` 用唯一完成标记和退出码保存串口命令结果，保留原始记录。
- 在线确认 tty0 与保留的 efifb0 bootconsole 同时写屏，能解释滚动时重叠文字。暂时关闭 ignore_loglevel、降低 console 日志级别并清屏显示开发状态，不改启动镜像；下一轮可去掉 keep_bootcon 进行正常控制台交接测试。
- 用户明确要求后续不要每轮恢复备份再重刷。遵循此偏好：保留 Linux 测试状态，优先串口在线诊断；需要更新时直接替换测试产物，只有用户要求回原系统或异常需要恢复时再恢复原厂。原厂备份与哈希保持保留。不得把此前回读结果写成本轮已回读的证据。
- 串口无节流大段输出测试发生丢字节，不能把普通完成标记当作文件完整性证明。新增 `serial-pull.py`：复制源文件到 /run 私有快照，每次读取 4 KiB，并校验完整文件 SHA-256，校验失败不保存结果。256 KiB 随机数据分块读回校验通过；44,580 字节完整 dmesg 也已校验并保存为 `dmesg-verified.txt`。此前未经哈希校验的串口全文只能作辅助记录。
- 在线审查在 uptime 575.45 秒时仍为 configured/high-speed。按 GPT PARTNAME 定位 `/dev/sde9` boot（start 538672、size 196608，512 字节扇区），直接只读 SHA-256 得到本次原厂备份哈希 `fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`，确认本轮自动恢复了完整 boot。patch 仍是 v10 测试内容，按用户要求继续保留，不恢复、不重启原系统。

### v11 显示、触控识别及电量计

- v10 在线运行到 1252 秒仍可串口交互，CPU 温度约 32.4°C；TSENS 的 25 个传感器可以读取。无 power_supply、backlight，只有 simpledrm。I2C_QCOM_GENI 为未装载模块，I2C13 disabled；touch reset GPIO38 仍为输入下拉，IRQ39 也是输入下拉。CPUfreq 因 ICC 依赖未就绪而延迟。
- 华为 MRR/W29_VA 的触控配置明确指定 GTX8、chip_name 7382、地址 0x5d、GPIO38/39，VCC=PM8150 L13 3.008V、IOVDD=PM8150A L1 1.8V。v11 启用 I2C13（100kHz，删除未实现 ICC 依赖），将 GENI I2C 驱动编入内核，增加并保留对应电源；触控节点仍 disabled，不绑定不兼容的通用 GT9xx 驱动。
- 附带 `gt7382-read-id` 只读取 0x8240 的 ID。可选 --reset 先核对 GPIO 控制器标签 f100000.pinctrl 与 181 条线，再使用 GPIO38 执行华为源码的 10ms 低、440ms 高等待流程；不刷写触控固件或配置。
- 移除 keep_bootcon/ignore_loglevel，采用正常 earlycon → tty0 交接。initramfs 包含 Terminus 16×32 控制台字体并清屏，目标是解决双控制台重叠、文字过小；实际显示需用户观察。
- 编入 qcom_fg。PM8150B gen4 ops 不设置温度阈值；使用现有电量计状态，不加载充电配置。去掉指向禁用 charger 的 power-supplies 依赖。电池设计容量从参考板 8840mAh 改为华为三个 MRR profile 的 7150mAh，最大设计电压 4.4V，移除无本机依据的能量值；未启用充电控制。
- 内核和 initramfs 构建完成，ESP 内容预检和 14 项普通测试通过，3 项需 root 的 loop 集成测试此前已通过，本次未重复。产物隔离于 out/candidate-v11，patch SHA-256 `07f1e309e292297afb61db0178fdbe052aa3ae7d8f24b426e1a2a35b1e9aa502`。用户已进入 Fastboot，本次直接更新 v11，不恢复原厂分区。

### v11 实机结果：稳定显示、GT7382 输入，温度读数有误

- 16:56:01 直接刷入 v11；未手动恢复原厂分区。USB CDC COM26 持续可交互。uptime 1071.44 秒再次只读校验完整 `/dev/sde9`，得到原厂 boot 哈希 `fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`。patch 继续保留测试内容。
- 用户确认文字变大、清楚、没有重叠，画面稳定。`/proc/consoles` 仅 tty0；early efifb 已正常交接。simpledrm 提供 1600×2560、32bpp、stride=6400。尚无原生面板/背光驱动。
- I2C 总线位于 `/sys/bus/i2c/devices/i2c-13`；不能因缺少旧的 `/sys/class/i2c-adapter` 路径判定总线不存在。不执行复位就读出 0x8240：`37 33 38 32 00 00 03 19`，PID 为 7382。
- 在线加载 `drivers/mrr-gt7382/` 诊断模块，匹配当前内核 vermagic，所有依赖由该内核的 vmlinux.symvers 解析。注册 input/event3。仅对 ready 坐标事件写 0x824e=0 进行确认，不下载触控固件、不写配置或 NVM。当前使用有 evdev 读者时才运行的 20ms 轮询；IRQ、手写笔、休眠待实现。
- 可恢复的 framebuffer/evdev 联合测试中，用户确认青色轨迹与手指位置一致。记录 889 帧：157 帧无接触、476 帧单指、110 帧双指，另有 3–5 点事件。不能据此声称十点或手写笔已验证。结束后恢复 framebuffer 和 VT 模式。
- 触控协议测试覆盖 checksum、截断、重复/异常 ID、坐标越界、释放帧、拒绝 pen 格式和十点解码；ASan/UBSan 通过。此为解析器测试，不是十点实机验证。
- `serial-push.py` 只上传到 `/run` 新文件，短行分块，整体 SHA-256 校验后发布，不自动执行；已用于上传模块和显示测试程序。完整触控日志 54,995 字节，SHA-256 `a63ff59e2a2f20ee2f3dee573d47d1003df2dab28fe958a20ec7d5b7263fec43`。完整 dmesg 46,309 字节，SHA-256 `6e551142a3e7a724ce4f49de46839b37492d958ee52ef621b68ed7c9d96c9386`。文件位于 `out/candidate-v11/`。
- qcom-battery 可读电压约 4.34V、容量 99%、设计容量 7150mAh，但 temperature=530（53°C）和所有阈值=-300（-30°C）不可信；CPU TSENS 同期约 32–33°C。新增电池 thermal_zone0 后，CPU 温度须按 type 查找，不能继续把 zone0 当 CPU。
- 华为源代码明确使用 ADC5 的 0x2a（30K 上拉）、LUT index=1 温度曲线。当前 qcom_fg 的 Gen4 直接寄存器乘十及复用 Gen3 阈值不适用。v12 准备改为原厂 ADC 曲线，转换为 IIO 毫摄氏度，再由 power_supply 转为十分之一摄氏度；不启用充电管理。

### v12 候选包（构建完成，等待实机验证）

- `patches/0001-mrr-battery-temperature.patch` 添加原厂 30K/LUT1 曲线，ADC 通道必须明确指定本机标记及 LUT1；缺少匹配或热敏电阻读数越界时报错，不输出伪造温度。Gen4 使用 IIO 温度，移除 Gen3 温度阈值读法（返回 ENODATA）。未改充电寄存器、未启用充电驱动。
- ADC、换算公共库编入内核，DTS 增加实际 0x2a 通道与 batt_therm 引用。已构建的 initramfs 包含与本轮内核匹配的触控模块和显示测试程序，开机自动实例化已识别的 I2C13/0x5d。
- `scripts/apply-kernel-patches.sh` 检查补丁是否已经应用，冲突则停止；`scripts/build-touch-module.sh` 使用本轮 vmlinux.symvers。构建只做 Image 时未生成 Module.symvers 的警告已检查，模块全部依赖由显式 vmlinux.symvers 解析，没有忽略 unresolved symbol 错误。
- 触控解析器检查通过；从实际修改的内核源码提取温度换算函数编译测试，已覆盖负温、单位、已知 LUT 节点、插值、单调性及开路/短路范围拒绝。既有测试 14 项通过，3 项 root loop 集成测试本轮未重复。最终 ESP、initramfs 内容、模块一致性与 DT 通道 0x2a/LUT1 均通过离线检查。
- 产物 `out/candidate-v12/sha256.json`。patch SHA-256 `85e628d8efdddae52e51dbadece9368469f9b9eb6bc2a815619815bfe7c25a97`；UEFI boot 沿用 v8 SHA-256 `9ba4cc2e8e0f08c192016f9b929479be57d6edb90c268583d497fe8c24c30a14`。尚未刷入，不能把温度换算测试写成实机温度已验证。

### v12 实机测试（2026-11-10 晚间）

- 21:17:17 主机日志记录 Fastboot 对序列号 UDT6R21714000933 写入 patch、boot 及 reboot 全部返回 OKAY。镜像哈希与上述候选记录一致。没有手动恢复原厂分区。
- Linux #5 启动，USB COM26 正常。新增 PM8150B ADC5 通道输出 25,500–25,600 毫摄氏度，power_supply 同期输出 255–256（25.5–25.6°C）；五次两秒间隔采样符合此范围。此前错误的四个 Gen3 温度阈值不再出现在 uevent。绝对温度尚未用外部温度计标定，不等于充电管理或完整热保护已验证。
- 电压约 4.34–4.35V，容量 97%。电流样本有正有负；驱动在没有 charger 时根据瞬时电流推断 status，不能把该状态当作充电驱动已工作。Linux 仍未接管充电控制。
- 触控模块在启动 0.21 秒加载，0.35 秒创建 I2C 设备，但没有绑定输入设备；模块初版未打印失败原因。56.8 秒时 PID 可读为 7382，手动 bind 成功。因此证据指向早期探测时机，但尚无初次失败的具体返回码。
- 用户再次确认触控轨迹正确、画面稳定；记录 281 帧，结束后恢复 framebuffer/VT。日志 `touch-v12-verified.txt` 26,484 字节，SHA-256 `5cd81535461020e179891d14a5965960c95177d9ad389ee652c5e36716d9aa4f`。dmesg 44,389 字节，SHA-256 `90b076b709645fcf33e92d19b04254aea533a97d7b37ab01d700870b3a55b496`。
- uptime 约 175 秒只读校验完整 boot 得到本轮原厂 SHA-256 `fdf40cb51d9ebf95708e0e832ef37f5f80ac2f555dc09df4a7d8888e52d28a53`；patch 仍是 v12 测试内容。不会因 boot 已自动恢复而声称已撤销全部写入。
- 新 `initramfs-start-touch.sh` 在线测试通过：已绑定时执行、主动解绑后重新绑定、再次执行均确认绑定成功。驱动增加 PID 有界重试及首个失败/最终失败诊断，下一候选需冷启动验证。启动 helper 异步执行以保留 USB shell。

### v13 准备：触控启动时机与最低频率 CPUfreq

- v12 的 CPUfreq 延迟在 `dev_pm_opp_of_find_icc_paths()`。源码明确支持没有 DT OPP 表时从固件已配置的硬件 LUT 读取频率/电压，并关闭 ICC scaling。bringup DTS 对全部八个 CPU 删除 interconnects 与 operating-points-v2，保留 freq-domain、时钟及 cooling 描述；不修改共享 sm8250.dtsi 或开启此前禁用的 ICC provider。
- 默认 governor 改为 powersave，首次测试停在硬件支持的最低频率，不直接启用自动升频。仍依赖固件 interconnect votes 和显示 ignore-unused 参数，不代表系统低功耗或 suspend 已实现。
- 内核、DTB、匹配模块已构建；触控解析器 sanitizer 检查通过。最终包增加 CPU 节点、默认 governor、ADC 通道、initramfs 启动 helper/模块一致性检查。待包验证及下一次实机测试。

- v13 最终 ESP 与 patch 布局验证通过；CPU 八个节点均没有 ICC/DT OPP 依赖，实际 config 为默认 powersave，打包模块及启动 helper 与本轮产物一致。14 项普通测试通过，3 项 root loop 集成测试未重复。`out/candidate-v13/sha256.json` 已保存；patch SHA-256 `f076a2d3d9a0329dea55cf6cbb290b46e7307c71cfe808b6d0f4ff26be6b125b`。尚未刷入，等待进入 Fastboot。
- v12 uptime 398.88 秒复查：USB configured、watchdog inactive，电池 25.6°C、CPU0 TSENS 28.9°C，未发现 BUG/Oops/触控传输错误。普通 grep 匹配到的 `panic=0` 是启动参数，不是 panic 发生记录。

### v13 实机：触控自动绑定和受限 CPU 调频

- 主机日志时间 21:28:45 直接更新 v13，仍使用 v8 UEFI。Linux #6；没有手动恢复原厂系统。uptime 约 310 秒完整 boot 哈希与 `out/preflash-v2` 原厂内容一致；patch 继续保留 v13 测试内容。
- GT7382 在 0.905 秒自动绑定，PID 在第 1 次读取即成功。证明本次启动成功，不证明 20 次有界重试路径已经在实机触发。
- CPU0–3、4–6、7 三组硬件 LUT 调频已生效。默认 powersave 最低请求分别为 300000、710400、844800 kHz；第一组最低硬件测量为 288000 kHz。相邻频率切换测试通过。
- 三组分别将最大频率临时限制为 979200、940800、960000 kHz，再用 schedutil 和 8 秒定核整数负载验证升频与回落。采样 CPU/电池最高温度 32.8°C，USB 保持连接；结束恢复 powersave 与原最大频率。未验证全频率性能，也没有实现完整系统低功耗。
- 用户确认最低频率下画面稳定、触控正常；触控记录 458 帧并有最终释放，测试程序恢复 framebuffer/VT。完整日志 `touch-v13-verified.txt` SHA-256 `284f5e171396b5420434690ac91f19a8c692a4acc34b9a12767a2a716cee7760`；CPU 负载记录 `cpufreq-load-verified.txt` SHA-256 `6cd74efd9ad00badab6ac0620204c7d0fe3379aaa5d874fb6094d377c248215f`。

### v13 在线背光：连续写入才产生可见亮度变化

- 华为 W29_VA 源码给出主路 QUP11/0xa8c000，副路 vendor i2c0 别名实际指向 mainline i2c2/0x988000。不是主线 i2c0。两路背光 enable GPIO10/154、bias GPIO11/12 和面板 reset GPIO75 均未改动。
- `drivers/mrr-backlight-bus/` 一次启动诊断模块核对板型、控制器地址、资源大小和节点后，通过 OF changeset 禁用从参考板继承的不匹配 KTZ8866 子节点，去除两路 ICC 依赖并启用副路。模块不直接写 I2C 或 GPIO，无卸载入口；更改只存在于本轮 RAM，尚未持久打包。
- 仅探测原厂列出的 5 种芯片亮度寄存器，两路均只有 0x31 响应。控制元组 `c3 c7 92 00`、亮度 `4a 00`（74）和调光配置 08=10、09=7f、0a=04 与 RT8555 原厂配置一致。
- 前两次将亮度 74 改成 37，分别写 04h、05h，再回读确认并恢复。用户没有看到可见变化；不能把寄存器读写成功作为亮度生效证明。
- 官方 [RT8555 DS8555-01](https://www.richtek.com/assets/product_file/RT8555/DS8555-01.pdf) 第 15 页 Table 9 说明：01h[7]=1 的 10 位模式要求 04h、05h series write；第 7 页给出地址自增多字节传输。当前 01h=c7，00h=c3 的 bit1 选择 I2C 亮度源。
- `rt8555-dim-test --dim-series` 改为单笔 `[04h, LSB, MSB]` I2C 传输，74→37 保持 20 秒→74。回读确认两路恢复，用户明确确认“看到整屏变暗并恢复”。这支持此前分笔传输没有更新有效亮度锁存；不需要改 PWM 模式、电流或电压。
- 新增 `drivers/mrr-rt8555/` 配对背光诊断模块，注册 `mrr_rt8555_diag`。精确匹配板型/总线地址并占用两个 I2C client，加载时只读；连续写入亮度并校验两侧；失败尝试回退两侧，回退失败则禁用后续更新；卸载尝试恢复并校验最初亮度。
- 此阶段上限限定为加载时的亮度（本机 74），仅接受非零亮度，未验证的零亮度/熄屏返回错误。对原厂指出的闪烁编码向下调整一步，`actual_brightness` 返回两侧一致的真实寄存器值。这是有意受限的 bring-up 接口，不是全亮度/熄屏/休眠功能已完成。W=1 模块构建成功，依赖由当前内核 vmlinux.symvers 解析；加载成功且 max/brightness/actual 均为 74。
- 真机 sysfs 测试请求 37→48→74，实际两路为 37→47→74（48 属于需避开的低四位全零编码）；0、75 和 bl_power=4 都被拒绝，亮度保持 74。另在实际亮度 37 时卸载模块，独立读取两路 00..05 和 08..0a 确认亮度 74、配置原值；重新加载后仍为 74。I2C 故障回退路径尚未通过实际故障注入测试。
- 在线模块 SHA-256 `7cd66409930cd387f8dd357b87f47a612aaf7a9500afc150c1f8534ad3ed78bf`。源码 `drivers/mrr-rt8555/mrr_rt8555.c`，构建脚本 `scripts/build-backlight-module.sh`；本轮模块及总线修改均仅在 RAM，没有写入 v13 ESP/initramfs 或刷写分区。
- 最终 uptime 约 1960 秒（32 分钟），USB configured、触控仍绑定、三个 policy 为 powersave，电池 276（27.6°C），背光请求/实际均为 74。完整新 dmesg 48,664 字节，SHA-256 `2dfef520a515c608bcde39e66e7aeefbabfc2b1f95914ec9448c21df13635347`；未发现 BUG/Oops/Call trace，文件 `out/candidate-v13/dmesg-backlight-verified.txt`。仍保留原厂 boot、v13 测试 patch，本轮没有恢复重刷循环。

### v13 在线桌面及双系统存储实验

- Alpine/Xfce 在 `/run/mrr-desktop` 运行，Xorg fbdev + libinput。修正 udev 初始化和真实 event 设备路径后，用户确认桌面正常、触点准确，菜单和文件夹可打开。仍是 RAM 桌面，重启不保存。
- 用户不接受 patch 中 24 MiB 可写 home 的限制；该方案及 candidate-v14 已弃用，没有刷入。相关构建入口禁用，diag-loop 的 home 映射已移除；原诊断写盘身份检查 4 项测试通过，C 工具重新编译通过。
- 新发现：原盘主线 F2FS 挂载失败来自华为 CP 标志重排和追加 NAT/SIT 日志，不是原盘损坏。严格只读兼容模块成功挂载，约 100 GiB 空闲。userdata 根目录未加密，local 子目录加密。
- 在块只读 userdata 上创建普通 dm snapshot，COW 位于 RAM，不合并、不透传 discard。32 MiB 随机文件、128 个小文件及 128 MiB ext4 镜像内嵌读写/重挂载校验通过。
- 用户开源包中原版 fsck.f2fs 已编译；以 dry-run 对块只读快照及原盘检查均返回 0，所有元数据计数/位图检查通过。原盘两组检查点覆盖的前 6 MiB 前后逐字节一致。
- 实验模块实测拒绝非指定 dm 设备；结束后已卸载并恢复只读模块挂载。桌面继续运行，boot/patch 没有重刷，真实 userdata 从未改成可写。大容量持久安装仍未完成；还需华为内核往返兼容、异常恢复和正式目录策略验证。完整依据和限制见 `docs/linux-storage-validation.md`。

### 2026-11-11：桌面易用性与电脑端存储恢复验证

- 用户确认放大后的界面大小合适，屏幕键盘能正常输入 `linux123`。设置 helper 与首次登录配置已集成 desktop-v2 根文件系统归档，仍不是已安装到平板的持久系统。
- 电脑 QEMU 中以开源包的华为 4.19.157 文件系统与 v13 主线内核完成五阶段往返。扩展日志优化开启，检查点包含 0xc45；文件哈希、属主/权限、用户与 SELinux 扩展属性、空加密目录策略保留。未运行完整 HarmonyOS 用户空间，也未测试加密数据读取。
- r2 实验写入模块补齐 xattr/ACL/security 私有编译选项；实验只允许指定 dm 测试设备。真机仍加载只读模块，没有换成实验写入模块。
- fsync 后强制停止 QEMU，华为内核恢复小文件和 8 MiB 覆写文件，2048 个数据块恢复、SHA-256 与原版 fsck 检查通过。仅为指定崩溃点测试；不代表真实 UFS 或嵌套 ext4 的断电恢复已经验证。
- 真机 uptime 约 2:40 时复查 Xorg/Xfce/键盘运行，电池 29.6°C，userdata 块只读与 ro 挂载仍有效。没有重启、刷写、恢复备份或变更真实 userdata。详情及证据路径见 `docs/linux-storage-validation.md`。

### 2026-11-11：按用户要求跳过备份，完成持久安装与重启往返

- 用户明确“不用备份没必要”。安装只新增 userdata 根下 `mrr-linux/desktop.img`，未改分区表或格式化 userdata。此阶段真实 userdata 已开放写入，不能再沿用早期“全程只读”的描述。
- 16 GiB ext4 文件初装全哈希一致；原版华为 fsck dry-run 通过；内外层卸载重挂载文件保留，桌面成功迁移到持久镜像。
- 正常退出至 HarmonyOS 后 ADB 确认启动完成。刷入 v15 后 Linux 自动进入桌面，测试文件仍在；用户确认显示与触控正常、持久测试文件及返回原系统图标可见。桌面退出请求通道再次回 HarmonyOS 成功。
- v15 背光首次加载时机失败已定位，v16 增加总线等待。RTC 在线读取成功但原始计数不等于日期，新增 Linux 镜像内的 UTC 锚点，无硬件设时。v16 尚未单独冷启动验证。
- 用户要求永久双系统菜单。v17-menu-test 已加入 HarmonyOS 原生内核跳转入口并刷入测试；沿用自动回退 UEFI，尚未关闭回退，尚不能宣称无需电脑自由切换。具体证据见存储文档末尾。
