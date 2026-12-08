# MRR-W29 UEFI（EDK2 / SimpleInit）启动线：剥离说明、原理、结构与踩坑全集

> 状态：历史 / 备选（当前启动链已切到 recovery FIT；本线保留作 Windows ARM64 前置）— 2026-11-28
>
> 本文把「UEFI 线」从当前 Linux 主线里切出来单独成篇。凡是与 recovery/FIT 有关的内容只在对照表里出现，不混写。
> 坑的原始记录仍在 `uefi-port-notes.md`（§1–21）与 `uefi-menu-validation.md`；本文按机制重排并补上"为什么"。

---

## 0. 先划清边界：现在跑的不是这条线

当前真机启动链（2026-11-26 实测，见 `restore-procedure.md` v2）：

```
ABL → recovery(sda19) → [0,32MiB) Android boot 头 + [32MiB,96MiB) 的 FIT
     → U-Boot（作为 recovery 的 kernel，gzip 后 493,450 B）
     → FIT(conf-1) 里的 kernel.gz + ramdisk + dtb
```

三条硬证据：

| 证据 | 实测值 |
|---|---|
| `/proc/device-tree/chosen/u-boot,bootconf` | `conf-1`，与本地 FIT 的 `configurations.default` 一致 |
| initrd 字节数 | 设备 `linux,initrd-end − linux,initrd-start` = 23,898,793，与本地 initramfs 完全相等 |
| FIT 魔数位置 | recovery 偏移 **33,554,432**（32 MiB）处是 `d0 0d fe ed` |

**UEFI 线不是这条。** 它跑的是：`ABL → boot 分区（LUN4）→ BootShim + edk2 固件 → SimpleInit 菜单 → ESP 里的 Linux/Image`。

两条线只共享内核产物（Image / DTB / initramfs）与分区知识，**启动机制、介质、菜单、回退方式完全独立**。

| | UEFI 线（本文） | recovery 线（当前） |
|---|---|---|
| 载体 | `boot` 分区（LUN4，96 MiB） | `recovery` 分区（LUN0，96 MiB） |
| 首级载荷 | BootShim + `SM8250_UEFI.fd`，gzip 后塞进 Android boot 的 kernel 槽 | U-Boot（gzip）塞进 kernel 槽 |
| 二级 | 固件内 SimpleInit 菜单 | U-Boot 菜单 / 直接按 FIT 启动 |
| 内核来源 | ESP `/linux/Image` + `/linux/initrd.img` | recovery 32 MiB 之后的 FIT |
| 容量上限 | **kernel_size ≤ 6,110,000 B**（ABL 限制） | FIT 窗口 64 MiB（96−32） |
| 回鸿蒙 | 写回 stock boot 再 reset（AutoReturnDxe 或 MrrHarmonyApp） | boot 分区从未被改，直接重启即回鸿蒙 |
| 现状 | 历史/备选；最后硬件验证 v18 | **在役**（Arch 桌面、相机 bring-up 都在这条上） |

> 注意：`scripts/package-arch-flash.sh` 注释里"stock ANDROID! header + UEFI/ESP stage"是**旧字样残留**，那 32 MiB 里装的是 U-Boot，不是 UEFI。这类混写就是本次要剥离的原因之一。

---

## 1. 实现原理

### 1.1 ABL 的契约：为什么"把 UEFI 塞进 boot 分区"可行

华为 XBL/ABL 只认 Android boot image v2：

- 读 header（page size、kernel/ramdisk/dtb 的 size 与 offset、cmdline、board）；
- 把 `kernel` 解压/加载到 `kernel_offset`，跳进去；
- `boot` 分区**没有 vbmeta**，ABL 不校验签名 ⇒ 可以放任意 payload（多次实证）。
  （`recovery` 分区有 `recovery_vbmeta`，未签名 payload 会被 AVB 拦下并回退 EDL——这是当初放弃"recovery 放 UEFI"的原因。）

于是 payload 的做法是：**保留原厂 boot 的全部元数据，只把 kernel 槽换掉**。

```
原厂 boot.img (96 MiB readback)
├─ header v2, page=4096, cmdline/board/os_version 原样
├─ kernel  ← gzip(BootShim.bin + SM8250_UEFI.fd)   ← 只有这里变
├─ ramdisk ← 原厂 recovery ramdisk 原样（519,986 B）
└─ dtb/dtbo ← 原厂 ABL 用 DTB 原样（不能被 Linux DTB 替换）
```

`scripts/pack_uefi.py` 就是干这件事：从完整 96 MiB 回读里解出 header 与 DTB，重组 mkbootimg，并断言：

- `version==2 && header_size==1660 && page∈{2048,4096}`；
- DTB 段必须 4 字节魔数 `d0 0d fe ed`；
- **gzip 后的 payload ≤ 6,110,000 B**（ABL 实测上限）；
- 打包后原厂 DTB 段逐字节不变。

BootShim 只有 144 B，是一个位置无关的小桩：被 ABL 当 kernel 加载后，它把紧随其后的 FD 搬到目标地址再跳过去。真正的固件是 `SM8250_UEFI.fd`（最近一次构建 7,340,032 B）。

### 1.2 固件内部：PrePi → DXE → BDS → SimpleInit

```
SM8250_UEFI.fd
└─ FV
   ├─ PEI/PrePi：建 HOB、MMU、解压 DXEFV
   ├─ DXE Core：内存服务 / GCD / 事件 / 驱动调度
   ├─ DXE 驱动：UFS、ext2/exfat/f2fs/ntfs、GOP、Xhci+UsbKb、MrrButtonsDxe…
   ├─ BDS：PcdPlatformBootTimeOut=0 ⇒ 不停顿
   └─ SimpleInit（FV 启动项，先于磁盘卷项）
      ├─ 内嵌 rootfs（GUI、字体、Lua）
      ├─ 从所有 FAT 卷读 simpleinit.uefi.{cfg,conf}
      └─ 菜单 → linux-boot → StartImage
```

SimpleInit 在 `PlatformBootManagerBeforeConsole` 里注册为 FV 启动项（`PlatformBm.c`），并且 `PcdPlatformBootTimeOut=0`，所以它稳定抢在磁盘卷启动项之前。菜单上半部分来自 `boot.configs.*`，下半部分是内置项（continue / simple-init / uefi-bootmenu / reboots）。

### 1.3 交给 Linux 的方式

- `boot.configs.<name>.mode = "linux"`；
- `extra.kernel = "@esp:/linux/Image"`（**必须带 `@tag:`**，裸 `/xxx` 会解析到 SimpleInit 所在 FV 卷，必失败）；
- `extra.dtb = "@esp:/linux/mrr-w29.dtb"` 或 `extra.pass_kernel_fdt_as_dtb = true`（用 ABL 的 DT）；
- initrd 走 `LOAD_FILE2 + LINUX_EFI_INITRD_MEDIA_GUID`（所以**不能**用 `\EFI\BOOT\BOOTAA64.EFI` 绕过 SimpleInit：BDS 自动卷项不填 LoadOptions，initrd 起不来）；
- 最后 `StartImage` 跳内核，内核 EFI stub 自己做 `ExitBootServices`。

### 1.4 回鸿蒙的两种实现（都不能"直接跳 Android kernel"）

| 方式 | 做法 | 结论 |
|---|---|---|
| `AutoReturnDxe`（v2–v18） | 驱动入口点把 patch 里的 stock blob 整块写回 `boot`，再 `ResetSystem` | 可用，但**常驻会改变内存布局**（见 §6） |
| `MrrHarmonyApp`（no-return 起） | 菜单项显式启动一个 FV UEFI App：校验 ESP 里的 `stockboot.img`，逐块写回 `boot` 并回读校验，再 reset | 可用，且只在用户选择时写盘 |
| SimpleInit `abootimg` | 解析 Android boot image 后直接跳 kernel | **死路**：`src/linux-boot/arm.c` 明确 `FIXME: cannot boot qualcomm android kernel now`，不走 ABL 的 vendor handoff |

---

## 2. 结构

### 2.1 代码与构建树

仓库里只存"平台差异文件"，真正的 edk2 在 WSL 的 `~/edk2-msm`（约 2.5 GB，Renegade 的 sm8250 树，平台底子是三星 r8q / S20 FE 5G）：

| 仓库文件（`edk2-src/`） | 作用 | 关键点 |
|---|---|---|
| `mrr-w29.dsc` | 平台描述 | 1600×2560、FB `0x9C000000`、`PcdImageProtectionPolicy=0x0`（临时绕过）、`PcdPlatformBootTimeOut=0` |
| `mrr-w29.fdf.inc` | FV 追加项 | FS 驱动、ACPI 表、MrrButtonsDxe、MrrHarmonyApp；**不含 AutoReturnDxe** |
| `AutoReturnDxe.c/.inf` | 自动回退驱动 | v18 之前的核心；no-return 起被彻底移除 |
| `MrrButtonsDxe.c/.inf` | 本机按键驱动 | PM8150 GPIO6 + PON RESIN/KPDPWR，只读 |
| `MrrHarmonyApp.c/.inf` | 显式回鸿蒙 App | 校验 `\stockboot.img` → 写 `boot` → 逐块回读 → reset |
| `PlatformMemoryMapLib.c/.inf` | 内存图 | 由 `gen_memmap.py` 生成，**手改会丢** |

外部树关键路径：

```
~/edk2-msm/
├─ Platform/Qualcomm/sm8250/        # 平台基座（来自 r8q）
├─ Platform/Huawei/sm8250/          # 注入点：dsc/fdf/DXE/ACPI/MemoryMapLib
├─ Silicon/Qualcomm/sm8250/         # SoC 硅片定义
├─ Common/edk2 + Common/edk2-platforms
├─ GPLDrivers/Library/SimpleInit/   # 菜单 + linux-boot + 内嵌 rootfs
├─ tools/BootShim/BootShim.bin      # 144 B 位置无关桩
├─ tools/mkbootimg.py
└─ workspace/Build/mrr-w29/RELEASE_GCC5/FV/
    ├─ SM8250_UEFI.fd                # 最近构建 7,340,032 B（11-14）
    └─ FVMAIN.Fv.txt                 # 89 行，用来核对 GUID
```

构建：`./build.sh -d mrr-w29 -t GCC5 --skip-rootfs-gen`，再由 `scripts/build_uefi.sh <stock boot>` 注入文件、做断言、清 `Build/mrr-w29`、生成 rootfs、打包。

### 2.2 固件内容（FV 里到底有什么）

- EDK2 核心 + PrePi/DXE；
- UFS 存储栈；ext2 / exfat / f2fs / ntfs 四个 FS 驱动（按预编译 EFI 放入 FV）；
- 显示 GOP（1600×2560，FB `0x9C000000`）；
- USB：XhciDxe / UsbBusDxe / UsbKbDxe（OTG 键盘可用）；
- 输入：`MrrButtonsDxe`（**替换掉**联想 P11 Pro 的通用 ButtonsDxe）；
- 兼容层：`MrrHarmonyApp`（GUID `6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1`）；
- ACPI 表：APIC / CSRT / DBG2 / FACP / GTDT / IORT / MCFG / PPTT / TPM2（DSDT 仍是 r8q 模板，Windows 前必须重做）；
- SimpleInit + 内嵌 GUI rootfs（LZMA 进 FV）；
- `PcdImageProtectionPolicy=0x0`：跳过 DXE 映像 RO/XP 切换（v7 的临时绕过，**不是生产配置**）。

### 2.3 设备介质布局

| 分区 | 位置 | 用途 |
|---|---|---|
| `boot` | **LUN4**，sector 67334，96 MiB | 平时=原厂 HarmonyOS；测试时=UEFI payload；**无 vbmeta** |
| `patch` | LUN0，LBA 188928（0x2E200），256 MiB | ESP + stock 备份 + fb dump + 诊断块 |
| `reserved1` | LUN0，sector 10248（0x2808），2040 sectors，8 MiB | FAT16：`simpleinit.uefi.cfg` + `simpleinit.log` |
| `cache` | LUN0 | 曾放 ESP 副本，**Android 每次启动会 BLKDISCARD 掉，已弃用** |
| `recovery` | LUN0，sector 146688，96 MiB | AVB 保护；当年放 UEFI 会被打回 EDL |

`patch` 两版布局（脚本不同，**不能混配**）：

| 版本 | 0 | +64 MiB | +160 MiB | 192 MiB | 208 MiB |
|---|---|---|---|---|---|
| v2（`pack_patch.py`，配 AutoReturnDxe） | ESP 64 MiB | 标记 `STOCKB02!`(9 B) + 96 MiB stock | — | fb dump | diag |
| v3（`pack_patch_permanent.py`，配 no-return） | ESP **160 MiB**（内含 `/stockboot.img`） | — | — | fb dump | diag |

ESP 里放什么：`/linux/Image`、`/linux/initrd.img`、`/linux/mrr-w29.dtb`、`/simpleinit.uefi.conf`、v3 还有 `/stockboot.img`；日志文件 `simpleinit.log` **必须预置成空文件**（见 §5）。

### 2.4 仓库脚本分工

| 脚本 | 职责 |
|---|---|
| `scripts/build_uefi.sh` | 注入平台文件 → 断言几何/内存图/GUID → 清平台 build 缓存 → 编译 → 打包成 boot img |
| `scripts/pack_uefi.py` | 用原厂 boot 的 header/DTB 重组，内核换成 gzip(BootShim+FD)，卡 6.11 MB |
| `scripts/wire-uefi-buttons.py` | 把 MrrButtonsDxe 接进 DSC/Apriori，移除通用 keypad |
| `scripts/pack-esp.sh` | 生成 64/160 MiB FAT ESP（`SIMPLEINIT_CONF` / `STOCK_BOOT` / `ESP_SIZE_MB`） |
| `scripts/pack_patch.py` / `pack_patch_permanent.py` | v2 / v3 patch 布局，含 sha 校验 |
| `scripts/verify-payload.sh` | 离线核对 ESP 里的 kernel/initrd/dtb/配置链 |
| `build-no-return-linux.sh` | 一键：no-return 固件 + 160 MiB ESP + v3 patch + reserved1 镜像 |
| `scripts/flash-stable-v1.ps1` / `flash-no-return-linux.ps1` | 刷 boot+patch（**默认 dry run，需 `-ConfirmFlash`**） |

---

## 3. 启动时序（端到端）

1. 上电，XBL 初始化 DDR、读 `uefiplat.cfg` 的内存图，ABL 读 `boot` header；
2. ABL 把 `kernel` 槽（gzip 的 BootShim+FD）解到 `kernel_offset`，跳 BootShim；
3. BootShim 把 FD 搬到 `0xCE000000` 区域并跳 PEI 入口（PrePi）；
4. PrePi 建 HOB、开 MMU、解压 DXEFV；DXE Core 初始化内存/GCD/事件；
5. 驱动依次绑定：UFS → Partition → FAT/ext → GOP → 输入；
6. BDS 读到 FV 启动项 SimpleInit（`PcdPlatformBootTimeOut=0`，不停顿）；
7. SimpleInit 枚举所有卷，加载 `simpleinit.uefi.{cfg,conf}`，合并成 store；
8. 菜单按 `boot.default/current/timeout` 选中项；`mode="linux"` 时从 ESP 读 Image/initrd/dtb，`StartImage`；
9. 内核 EFI stub 收尾：设 virtual map、`ExitBootServices`（**runtime 区必须 64 KiB 对齐**，否则这一步直接失败）；
10. 内核接管硬件；要回鸿蒙时，走 AutoReturnDxe/MrrHarmonyApp 把 stock 写回 `boot` 再 reset，交给 ABL。

---

## 4. 关键机制与设计约束

### 4.1 内存图：64 KiB 对齐是硬约束

XBL 给的 runtime 区原本是两段非对齐的：

```
Log Buffer 0x9FFF7000 + 0x8000
Info Blk   0x9FFFF000 + 0x1000
```

AArch64 的 `RUNTIME_PAGE_ALLOCATION_GRANULARITY = 0x10000`；`CoreTerminateMemoryMap`（`MdeModulePkg/Core/Dxe/Mem/Page.c:2156`）要求 runtime 描述符 start/end 都对齐，不齐就返回 `EFI_INVALID_PARAMETER`，内核 stub 打印：

```
ExitBootServices: A RUNTIME memory entry is not on a proper alignment.
```

修法（已固化在 `PlatformMemoryMapLib.c`）：

```
HLOS 8  0x9FFD0000 + 0x20000      （让出 28 KiB）
RtData  0x9FFF0000 + 0x10000      （两段合并，两端都 64 KiB 对齐）
```

**这份 .c 是 `gen_memmap.py` 的生成物**，手改会在下次重新生成时丢失——必须同步进生成器（这条一直是待办）。

### 4.2 帧缓冲几何：竖屏 1600×2560，stride 6400

- 基址 `0x9C000000`（DSC `PcdMipiFrameBufferAddress`）；
- 面板原生竖屏 **1600×2560**，不是 2560×1600；
- stride = 1600×4 = **6400**；可见区 1600×2560×4 = **0xFA0000（16.4 MB）**；
- 内存图里 `Display Reserved` 给的是 `0x9C000000 + 0x2400000`（36 MB），别拿它当可见区大小。

早期按 2560×1600 排版（stride 10240），并且按 0x2300000（36.7 MB）填色，**越界写 20 MB**，表现是文字错行、图形纵向拉伸平铺、整屏闪烁。

### 4.3 PE 重定位：GenFw 必须把 addend 写进槽位

macOS + lld 以 PIE 链接时：

1. 静态指针产生 `R_AARCH64_RELATIVE`，符号索引 0、值在 addend；
2. 链接器把它们放进动态节 `.rela`（`sh_info == 0`）；
3. 上游 `GenFw` 只处理 text/data 目标节，`sh_info==0` 整段跳过；
4. 早期补丁又把"符号索引 0"的重定位一律跳过 ⇒ **PE `.reloc` 为空**；
5. 加载时 DIR64 修正是"槽位当前值 + 加载基址"，槽位为 0 ⇒ 得到 `ImageBase+0` ⇒ 跳到 PE 文件头执行 ⇒ `Synchronous Exception`。

修法在 `BaseTools/Source/C/GenFw/Elf64Convert.c`：

- `WriteRelocations64`：对 `sh_info==0` 的 AArch64 动态节按 `r_offset` 反查目标节，把 `R_AARCH64_RELATIVE`(1027) 转 `EFI_IMAGE_REL_BASED_DIR64`；
- `WriteSections64`：**先把 addend 写进槽位**（PE 是增量修正）。

离线验证：`llvm-objdump -p <mod>.efi` 看 Data Directory Entry 5 非 0；解析 `.reloc` 的修正槽 8 字节必须等于 ELF 里的 addend。**改完必须删 `Build/.../AARCH64/**/*.efi`**，否则旧产物被复用（踩过）。

### 4.4 SimpleInit 配置：扁平、一行一键、类型敏感

正确形态（`build-no-return-linux.sh` 里可直接抄）：

```
locates.esp.by_gpt_name = "patch"
locates.esp.by_disk_label = "gpt"
logger.use_console = true
logger.file_output = "@esp:/simpleinit.log"
logger.old_file = "append"
logger.min_level = 0xAE00
boot.current = "mrr-w29"
boot.default = "mrr-w29"
boot.timeout = 10
boot.configs.mrr-w29.mode = "linux"
boot.configs.mrr-w29.extra.kernel = "@esp:/linux/Image"
boot.configs.mrr-w29.extra.initrd = "@esp:/linux/initrd.img"
boot.configs.mrr-w29.extra.dtb = "@esp:/linux/mrr-w29.dtb"
boot.configs.harmonyos.mode = "efi"
boot.configs.harmonyos.extra.efi_fv_guid = "6C8CB9F4-5A37-4B09-A54E-30D76C47F9B1"
```

语义坑：

- 块状 `boot { ... }` 或一行多键 ⇒ **静默解析失败**，菜单里那一项根本不存在；
- 字符串必须引号，整数不能加引号（`boot.timeout` 按整数解析）；
- `boot.current` 会在保存 store 时被删掉（`bootmenu.c:120-121` save=false）⇒ 放在**不会被回写**的卷（ESP）；
- SimpleInit 枚举**所有卷**，后加载的覆盖前面的 ⇒ 盘上多份配置会互相顶；`modem` 分区里早期实验留下的那份 `default="continue"` 就是典型案例（**永远不要写 modem 分区**）；
- `logger.file_output` 的文件不存在时走 TRUNCATE 分支，TRUNCATE 失败会把刚建的文件删掉 ⇒ **预置一个空 `simpleinit.log`**；
- `boot.second` 在 UEFI 下完全不参与。

### 4.5 输入：为什么原厂 ButtonsDxe 不行

FV 里的 `ButtonsDxe.efi` 是**联想 P11 Pro 的预编译件**（strings 里带 `P11_PRO_PLUS_ZUI13.1.549...`），`ConfigureButtonGPIOs` 硬编码联想机的 VOL+/VOL-/HOME GPIO，对 MRR-W29 无效。

替换为 `MrrButtonsDxe`：

- PM8150 GPIO6（active-low）+ PON `RESIN`/`KPDPWR`，**只读**，不写 PMIC；
- 通过 `ReadKeyStroke/WaitForKey` 采样，**不依赖 timer event**（这块板的 UEFI timer 不派发）；
- 按键边沿分离，失败读保留上一状态，首个按住键忽略到松开；
- 电源键发 `SCAN_SUSPEND` + 回车；
- 编译期断言 PMIC ABI 偏移：GPIO GUID `9ae91844-...` 的 `IrqStatus` 在 byte 56；PON GUID `9ba45b66-...` 的 `GetPonRtStatus` 在 byte 24。

触摸仍是缺口：本机是 **Novatek NT36xxx**，FV 里只有 Synaptics 驱动；可用方案是 OTG 键盘（Xhci+UsbKb 已在 FV），或自写 NT36 驱动。

### 4.6 自动回退的两种"触发器"都不可靠

- SimpleInit 的 linux-boot 直接 `StartImage`，**不发 `ReadyToBoot`**；
- 这块板的 UEFI **timer event 不派发**（`CreateEvent(EVT_TIMER)+SetTimer` 的回调等不到）；
- 所以 AutoReturnDxe 最终改成**驱动入口点直接写回 + `gBS->Stall` 重试**，完全不用事件。

---

## 5. 踩坑全集

### A. 构建 / 工具链

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| A1 | 控制台乱码、图形纵向拉伸平铺、整屏闪烁 | DSC 写 2560×1600，实际 FB 是 1600×2560，stride 用错 | DSC 改 1600/2560，所有 stride 10240→6400 |
| A2 | 早期探针把屏幕写花 / 越界 | 按 0x2300000（36.7 MB）填色，可见区只有 0xFA0000（16.4 MB） | 填色长度改 0xFA0000 |
| A3 | 驱动一进入口就 `Synchronous Exception`，栈顶 `ImageBase+0` | `.reloc` 为空（GenFw 跳过 `sh_info==0`），DIR64 槽位为 0 | 修 `Elf64Convert.c`，addend 写槽位；删旧 `.efi` 强制重建 |
| A4 | 改了 GenFw 但行为没变 | `Build/.../AARCH64/**/*.efi` 缓存复用 | 删平台 build 树（`UEFI_CLEAN_BUILD=1`） |
| A5 | ABL 不认 payload / 开机无反应 | `kernel_size` 超过 6,110,000 B | 调 gzip 级别或裁功能；`pack_uefi.py` 直接拒绝 |
| A6 | 编译报 Error 7000/F002 | `CHAR8 Name[MEMORY_REGION_NAME_MAX_LENGTH]` 名字 >31 字符 | 区域名 ≤31 字符（`64KAligned` 那次就是 34 字符） |
| A7 | `strings FD \| grep 驱动名` 查不到 | FV 是压缩的 | 查 `FV/FVMAIN.Fv.txt` 的 GUID 清单 |

### B. 内存 / 固件布局

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| B1 | 内核打印 `ExitBootServices: A RUNTIME memory entry is not on a proper alignment.`，启动中止 | XBL 的 Log Buffer/Info Blk 不是 64 KiB 对齐 | 合并成 `RtData 0x9FFF0000+0x10000`，HLOS 8 让出 28 KiB |
| B2 | 重新生成内存图后 B1 复发 | `PlatformMemoryMapLib.c` 是 `gen_memmap.py` 生成物，手改会丢 | 把对齐逻辑写进生成器（**仍未做**） |
| B3 | 把 AutoReturnDxe 入口改成空函数后，SimpleInit 报 `Data abort: Translation fault`，PC 落在 `0x9CF37914`（帧缓冲里） | 驱动存在与否改变了 FV 布局与 DXE 内存分配，SimpleInit 依赖的那套页表/栈映射被破坏 | **只能整模块移除**（DSC/Apriori/FV 全部删），不能"留个空壳" |
| B4 | v19/v20 反复异常，回滚后正常 | 同上；`PcdImageProtectionPolicy=0x0` 说明早期页表本来就脆 | 已回滚 v18；永久菜单必须另做内存布局修复 |

### C. 启动链 / 回退

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| C1 | 刷了未签名 recovery payload → 重启进 9008 | `recovery` 有 `recovery_vbmeta`，AVB 校验失败回退 EDL | 不放 recovery；或同时刷 flags=2 的 vbmeta（后续方案） |
| C2 | AutoReturn 已写回，但 180 s 不自动重启、fb dump 全 0 | UEFI timer event 不派发；`ReadyToBoot` 也不发 | 入口点直接执行 + `gBS->Stall` 重试 |
| C3 | 回退永远校验不过、驱动静默放弃 | `"STOCKBOOT"` 是 **9** 字节，`AUTO_RETURN_STOCK_MARKER_BYTES` 写成 8 | 8 → 9；校验/拷贝源/blob 三者对齐 |
| C4 | 菜单"返回 HarmonyOS"选中后 SimpleInit 异常 | `abootimg=@esp:/stockboot.img` 只是"把 Android kernel 当 Linux kernel 跳"，不走 ABL handoff | 改为显式 UEFI App 写回 boot + reset（`MrrHarmonyApp`） |
| C5 | v61 刷完菜单能开 Linux，选鸿蒙就崩 | 同 C4；`arm.c` 里写着 `FIXME: cannot boot qualcomm android kernel now` | 永久放弃 SimpleInit 直接 chainload 鸿蒙 |
| C6 | v60 包在真机上出现 `[AutoReturn]` 日志并崩 | `build-permanent-v60.sh` 复制了 v59 profile 的旧 `boot-uefi-v2.img`（仍含 AutoReturn），却配了 v3 patch | 用 `stable-v1-no-auto-return-uefi` 的镜像（sha `c844f33f...`），并核对 FV GUID |
| C7 | 开机直接进鸿蒙、不进菜单 | `boot` 分区被写回 stock（AutoReturn 或手动恢复） | 重刷 payload；或在 Linux 里 `mrr-return-harmonyos --direct` 只做"回鸿蒙" |

### D. 配置 / 介质

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| D1 | 菜单里看不到自己写的项 | 用了块状语法或一行多键 | 扁平点号键，一行一个 |
| D2 | `boot.default` 被改成 `continue` | 多卷配置互相覆盖（含 modem 分区旧配置） | 只保留一处权威；或 ESP + reserved1 写同一组 selection 键；**绝不写 modem** |
| D3 | 重启后预选项丢失 | `boot.current` 保存时被删 | 把 `current` 放 ESP（不回写的卷），`default` 放两处 |
| D4 | `simpleinit.log` 永远为空 | 文件不存在 → TRUNCATE 分支失败 → 刚建的文件被删 | 卷里预置空 `simpleinit.log` |
| D5 | 改完 ESP 没生效 | Android 启动会擦 `cache` | ESP 只放 `patch`（LBA 188928） |
| D6 | 32 MiB ESP 装不下主线 Image | 未压缩 Image 25–35 MB | ESP 扩 64 → 160 MiB，patch 重排（v2→v3） |
| D7 | 日志时间戳是 2019-01-01 | RTC 未设置 | 无害；需要时在 UEFI 里设时间 |

### E. 输入 / 显示

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| E1 | 音量键、电源键无反应 | FV 里的 ButtonsDxe 是联想 P11 Pro 预编译件，GPIO 硬编码 | 换 `MrrButtonsDxe`（PM8150 GPIO6 + PON） |
| E2 | 触摸无反应 | 本机 NT36xxx，FV 只有 Synaptics | OTG 键盘过渡；或移植 NT36 |
| E3 | 驱动调试输出把菜单刷掉 | 按键驱动打印过多 | 减少打印；用 fb dump 取证 |

### F. 操作 / 恢复

| # | 症状 | 根因 | 修法 |
|---|---|---|---|
| F1 | `su -c dd` 报 "0 bytes copied" | `/sdcard` 在 Magisk root 上下文不可见 | 源/目标都放 `/data/local/tmp/` |
| F2 | 想用 EDL peek/poke 读 RAM / 清 cookie，全 failed | 华为 programmer 不支持 peek/poke；TCSR `0x01FD3000` 不能乱写 | 放弃；日志走 reserved1，恢复走物理断电组合键 |
| F3 | 回读 sha 对不上 | 按整分区读 vs 按镜像真实长度读 | 按真实长度读；多读一扇区就误判 |
| F4 | 刷完 recovery 重启进鸿蒙 | `fastboot reboot` 走默认启动 | **必须 `fastboot reboot recovery`**；禁用 `fastboot reboot` |
| F5 | 误写 modem 分区导致不可逆 | modem NV/固件 | 红线：永不写 modem |

---

## 6. 已判定死路与未完成项

| 项 | 结论 | 证据 |
|---|---|---|
| v19/v20"只禁用 AutoReturn 入口" | **死路**，SimpleInit 必崩 | `0x9CF37914` 落在帧缓冲；递归异常 |
| SimpleInit 直接 chainload HarmonyOS | **死路** | `linux-boot/arm.c` 的 FIXME；v61 实测崩 |
| EDL peek / poke | **不可用** | 三种地址实测 `failed`；华为 programmer 编译掉了 |
| UEFI 变量持久化 | **不可用** | `PcdEmuVariableNvModeEnable=TRUE`，状态只能走分区/文件 |
| DXE 映像保护 | **被临时关闭** | `PcdImageProtectionPolicy=0x0`，安全弱化，未修 |
| 触摸 | **未完成** | NT36 无驱动 |
| DSDT / Windows ARM64 | **未开始** | ACPI 只有 r8q 模板与通用表 |
| `gen_memmap.py` 对齐逻辑 | **未同步** | 手改的 .c 会在重生成时丢失 |

---

## 7. 与 recovery 线的边界、文件归属

### 7.1 对照（决策用）

| 维度 | UEFI 线 | recovery 线 |
|---|---|---|
| 迭代风险 | 每次改 boot 分区；写错就进鸿蒙/需恢复 | 只动 recovery；boot 永远原厂 |
| 容量 | kernel ≤ 6.11 MB，功能要裁 | FIT 窗口 64 MiB，Image+initrd+DTB 都够 |
| 调试 | SimpleInit 菜单 + reserved1 日志 + 屏幕 | U-Boot 菜单 + 串口/SSH，内核日志直接看 |
| 输入 | 需要按键驱动（已做） | U-Boot 按键/串口 |
| 回鸿蒙 | 写回 stock 再 reset | 重启即可 |
| 扩展 | **Windows ARM64 的唯一入口**（BOOTAA64.EFI on ESP） | 只能 Linux |
| 结论 | 保留、冻结、别再日常改 | 当前主线 |

### 7.2 文件归属（真要剥离时按这张表）

**只属于 UEFI 线**：

- `edk2-src/`（8 个平台文件 + 2 个 .inf）
- `scripts/build_uefi.sh`、`pack_uefi.py`、`pack_patch.py`、`pack_patch_permanent.py`、`pack-esp.sh`、`wire-uefi-buttons.py`、`verify-payload.sh`
- `build-no-return-linux.sh`、`build-no-auto-return-uefi.sh`、`build-stable-v1*.sh`
- `scripts/flash-stable-v1*.ps1`、`flash-no-return-linux.ps1`
- `boot-uefi-v2.img`（v18，8,200,192 B，sha `9d4cfea…`）
- `docs/uefi-port-notes.md`、`docs/uefi-menu-validation.md`、本文

**属于 recovery 线（当前主线）**：

- `uboot/`、`build/u-boot-2026.10/`、`scripts/build-uboot-mrr-w29.sh`
- `scripts/build-dualboot-recovery-v*.sh`、`flash-dualboot-recovery-v*.ps1`
- `scripts/package-arch-flash.sh`、`out/arch-flash-*`
- `docs/restore-procedure.md`

**共享（两条线都用）**：

- `dts/`、`config/`、`scripts/setup-kernel.sh|apply-dts.sh|build_kernel.sh|make-initramfs.sh`
- 内核 Image / DTB / initramfs、`out/arch-v1`

> 注意：`out/dualboot-mrr-w29/`（U-Boot + FIT，11-14）属于 recovery 线的前身，**不是** UEFI 线产物；不要一起归档到 `2026-11-uefi/`。

### 7.3 物理归档建议

INDEX §6 里预留的 `archive/2026-11-uefi/` 可以放：`boot-uefi-v2.img` + 其 sha、`edk2-src/` 的快照、UEFI 专属脚本的副本、`docs/uefi-*.md` 的副本。

**不建议移动**（会断链/断构建）：

- `edk2-src/` 留在原位——`build_uefi.sh` 依赖它注入 `~/edk2-msm`；
- `docs/*.md` 不移动——README/INDEX 里有大量相对链接；
- `boot-uefi-v2.img` 可复制进 archive，原件保留（恢复 v18 要用）。

本次只做了文档层剥离（新增本文 + 修正 INDEX 状态），**没有移动任何文件**。

---

## 8. 若要复活：最小路径与红线

### 最小路径

```bash
# 1. 确认外部树在（约 2.5 GB）
ls ~/edk2-msm/Platform/Huawei/sm8250/mrr-w29.dsc

# 2. 用当前设备的完整 96 MiB stock boot 作输入（不要用 24 MB 的 kernel 片段）
#    /path/to/boot.img 必须是 ANDROID! 开头、末尾有 AVB footer

# 3. no-return 一键构建（产出 boot-uefi-v2.img / 160 MiB ESP / v3 patch / reserved1）
BASE_PROFILE=out/stable-v1 STOCK_BOOT=/path/to/boot.img \
  bash build-no-return-linux.sh

# 4. 离线核对（不刷机）
python3 scripts/verify-payload.sh out/no-return-linux/mrr-w29-esp.img
grep -c . ~/edk2-msm/workspace/Build/mrr-w29/RELEASE_GCC5/FV/FVMAIN.Fv.txt   # 期望 89 行
```

刷机（**只在确认后**）：`fastboot flash boot` + `fastboot flash patch` + `fastboot flash reserved1`，然后 `fastboot reboot`。

### 红线

1. **v2 patch（64 MiB ESP + STOCKB02!）只能配含 AutoReturnDxe 的 v18 固件；v3 patch 只能配 no-return 固件。** 混配 = v60 事故。
2. 刷 recovery 相关的东西，**必须 `fastboot reboot recovery`，禁用 `fastboot reboot`**（会进鸿蒙）。
3. 不写 `modem`、不写 `userdata`、不动 `boot` 的 stock 备份。
4. `kernel_size` 必须 ≤ 6,110,000 B，`pack_uefi.py` 会拦，但手工打包没有这层保护。
5. 每次改 `PlatformMemoryMapLib.c` 都要问一句"gen_memmap.py 同步了吗"。
6. `boot` 分区的 stock 备份（96 MiB 完整回读，含 AVB footer）必须随时可用。

---

## 9. 证据与产物

| 产物 | 大小 / SHA-256 | 说明 |
|---|---|---|
| `boot-uefi-v2.img` | 8,200,192 B / `9d4cfeacebf3a5f51f3b94d6d8f8680e6e0e147b8f91f11dfde40e2b725bc18a` | **v18，最后硬件验证的完整 UEFI payload**（含 AutoReturnDxe） |
| 同文件 header | kernel 6,008,517 / ramdisk 519,986 / page 4096 / header v2 | 正好卡在 6,110,000 预算内 |
| `SM8250_UEFI.fd` | 7,340,032 B（11-14 构建） | `FVMAIN.Fv.txt` 89 行 |
| v18 patch | `bfc46507dfaf9e719031ad9db5796291a1e6b154e17b53dc487c61f6d6d2c870` | 与 v18 boot 配对 |
| no-return UEFI（历史） | `c844f33ff1be26c0a973e99e54da1d950851476d12f101c23429b8d317b44a24` | 产物已不在 `out/`，脚本仍可重建 |
| v21 设计记录 | `docs/uefi-menu-validation.md` §v21 | AutoReturn 整模块移除的依据 |
| 原厂 boot 备份 | `out/preflash-v2/boot.img`，sha `fdf40cb5…` | 恢复用；96 MiB 完整回读 |

关键代码位置：

- 平台：`edk2-src/` ↔ `~/edk2-msm/Platform/Huawei/sm8250/`
- 菜单与 linux-boot：`~/edk2-msm/GPLDrivers/Library/SimpleInit/src/`
- 打包：`scripts/pack_uefi.py`、`scripts/pack_patch*.py`
- 构建入口：`scripts/build_uefi.sh`、`build-no-return-linux.sh`

---

## 10. 一页话总结

UEFI 线本质是"用 Android boot image 的壳，把 edk2 固件骗进 boot 分区"，再由 SimpleInit 当二级 bootloader 去 ESP 读 Linux。它最大的价值是**给 Windows ARM64 留了唯一的 UEFI 入口**；最大的代价是 6.11 MB 的 kernel 预算 + SimpleInit 的配置/内存布局脆弱性 + 每次迭代都要动 boot 分区。

当前主线已经用 recovery 里的 U-Boot + FIT 绕开了这些约束，所以这条线应当**冻结成备选**：代码和镜像留着，文档单列，不再参与日常刷机；要碰它时按 §8 的红线走。
