# MRR-W29 双系统桌面存储验证

## 范围

用户要求保留 HarmonyOS 双系统，不再在每轮测试之间恢复原厂分区。
用户已确认 Alpine/Xfce 触控、菜单、屏幕键盘和放大后的界面正常。
2026-11-11 已在 userdata 根下新建 `mrr-linux/desktop.img`，安装 16 GiB ext4 桌面镜像，
真机完成写入、完整 SHA-256、原版 fsck、卸载/重挂载和桌面切换。
**真实重启与 HarmonyOS 往返验证正在进行；下文早期 COW 实验本身不会永久保存用户文件。**

patch 中仅 24 MiB 可写 home 的方案已弃用。candidate-v14 是未验证、不得刷入的旧原型。
相关桌面构建入口已禁用；diag-loop 的 `--home` 支持已移除。默认诊断 ESP 的 64 MiB 边界不变。

## 读取兼容性

实际 userdata `/dev/sda41`：112373792768 字节，UUID `f9cc368c-cfb2-41df-8948-cd34b2e739da`。
主线与华为 `kernel/fs/hw_f2fs` 的检查点标志含义不同：

| 标志 | 主线 | 华为 |
|---|---|---|
| APPEND_SIT | 无 | 0x400 |
| APPEND_NAT | 无 | 0x800 |
| LARGE_NAT_BITMAP | 0x400 | 0x2000 |
| QUOTA_NEED_FSCK | 0x800 | 0x1000 |
| DISABLED | 0x1000 | 0x4000 |
| DISABLED_QUICK | 0x2000 | 0x10000 |
| RESIZEFS | 0x4000 | 0x8000 |

实际 clean checkpoint 为 0xc45，含 343 个 NAT 与 44 个 SIT 日志项。
扩展页紧随 cp_pack_total_block_count；直接清除 APPEND 标志会丢失元数据。
`build-huawei-f2fs-ro.py` 保留 CRC/边界检查，恢复追加日志，只接受本机 UUID、只读挂载和块级只读设备，禁止 remount。
真机挂载成功，约 100 GiB 可用。根目录未加密，`local` 目录已加密；不能把 `/data/local/tmp` 当作主线可直接访问的安装路径。

## 隔离写入验证

真实 `/dev/sda41` 全程 `blockdev --getro` 返回 1。
使用普通 dm `snapshot` target，origin 以 BLK_OPEN_READ 打开；不使用 snapshot-merge、snapshot-origin、discard-passdown。
COW 为 `/run/mrr-userdata-cow/cow`，384 MiB RAM 文件。创建脚本核对分区大小和 UUID。

1. `test-dm-cow-ram.sh`：8 MiB 合成只读 origin + 16 MiB COW。写入后 origin SHA-256 不变，销毁/重建映射后快照内容一致。
2. 实验模块只接受加载时指定的 dm major/minor、`dm-` 设备名和本机 UUID。不是通用写入驱动。初始超容量 NAT/SIT 日志通过现有影子表提交路径收敛到标准容量，提交检查点前验证容量，再清 APPEND 标志。原厂格式标志映射仍保留。
3. `test-huawei-f2fs-cow.sh`：创建目录、32 MiB 随机文件、重命名、128 个小文件、fsync/sync、卸载、只读重挂载；完整 SHA-256 和内容检查通过。
4. `test-cow-ext4-image.sh`：快照内写入 128 MiB ext4 镜像，循环挂载后创建 8 MiB 随机文件；先卸载内外两层，再重新挂载两层，完整 SHA-256 一致。
5. 原 userdata 前 6 MiB（含两份超级块与两组检查点）前后逐字节相同，SHA-256 `bcb23cccdb77289b55f0f5fe3b8a53235fd80601c315eb99de58f3b4723df9ac`。这是采样元数据比较，不是全 104.7 GiB 分区哈希；全盘保护依据是块只读和 snapshot 写入隔离。

记录在 `out/desktop-v1/`：`cow-isolation-test.txt`、`create-userdata-cow-r2.txt`、`cow-write-remount-test.txt`、`cow-ext4-image-test.txt`、`f2fs-cow-dmesg.txt`。
首次试图对物理 origin 挂载 COW 模块得到 Resource busy，是 dm 对设备的占用拒绝，**不作为模块自身 EPERM 守卫已经实测的证据**。
随后对合成 loop 设备测试，以及解除 snapshot 占用后对块只读的实际 userdata 测试，均返回 permission denied，确认模块拒绝非指定 dm 设备。记录 `cow-loop-guard.txt`、`vendor-fsck-baseline-guard.txt`。

## 华为原版检查工具独立验证

使用用户开源包 `Code_Opensource/external/f2fs-tools` 构建 AArch64 `fsck.f2fs`，未修改文件系统检查逻辑。
在独立 WSL Alpine 构建根 `/home/whyyds/mrr-fsck-build-root` 中安装编译依赖，执行：

```sh
autoreconf -fi
./configure --without-selinux --without-blkid --disable-shared
make -C lib -j8 CFLAGS='-O2 -DHAVE_LSEEK64=1'
make -C fsck -j8 CFLAGS='-O2 -DHAVE_LSEEK64=1'
```

`HAVE_LSEEK64=1` 仅修正 musl 的 lseek64 宏检测，避免重复声明；configure 已确认存在 lseek64 原型。
产物 `out/desktop-v1/vendor-fsck.f2fs` SHA-256 `414b4783bdd860afd563ace069a8cd008a52a1c2c9fa620352e2d0c467b06a50`。

快照卸载并设置块只读后运行 `fsck.f2fs --dry-run`：返回 0，checkpoint 38ba9c95、flags 0x45，NAT 可达性、SIT 位图、节点/文件/有效块计数、空闲段和 next offset 全部通过。
解除 dm 占用后，对仍为块只读的原 userdata 同样执行 `--dry-run`：返回 0，checkpoint 38ba9c8b、flags 0xc45，全部通过。
工具总是打印 `fixing SIT types` 的步骤标题；本次启用 dry-run 且设备为块只读，没有执行修复写盘。
完整日志 `vendor-fsck-cow.txt` SHA-256 `ea4de6b6afef2b61846b1f93481b00af096214cc7ea2032d11ec1ecb47de4f25`；
`vendor-fsck-original-r2.txt` SHA-256 `3959c576573a14aa30a447f90d5221fea09a234cb74761c85519ffc4ecb93f55`。

最后卸载实验写入模块、重新加载只读模块，原 userdata 挂载回 `/run/android-data-ro`。
原盘前 6 MiB 再次逐字节不变。桌面继续运行，没有重启或刷写 boot/patch。
RAM 中保留 COW 文件，但已移除 dm 映射；**一旦原系统启动并修改 origin，旧 COW 不能直接重新使用，也不能合并回原盘**。

## 华为内核往返与断电实验（2026-11-11，电脑端 QEMU）

以用户开源包的 4.19.157 内核构建 ARM64 virt 虚拟机，专用源码目录为
`/home/whyyds/mrr-vendor-kernel-src`。构建适配只处理最小配置下的调度桩函数、
编译器原型和不存在于虚拟机的华为硬件入口；`fs/hw_f2fs` 不作功能修改。
QEMU 内核绝不能刷入平板。脚本为 `prepare-vendor-qemu-source.py`、
`build-vendor-fs-qemu.sh`，源码来源检查为 `verify-vendor-fs-source.py`。
已逐一比对原压缩包中全部 39 个 `hw_f2fs` 文件，内容完全一致；哈希清单保存为
`out/desktop-v1/vendor-fs-source-verification.json`。

测试基盘为原版 mkfs 创建的 1 GiB 合成文件系统（4096 字节扇区、features 0xc81），
不含用户数据。每阶段创建独立 qcow2 子层，基盘 SHA-256 复核通过。
主线内核使用当前 v13 Image；dm-linear 仅提供实验模块的设备身份，真正的写入隔离在 qcow2。
华为内核启用 `fs/f2fs_wbopt/write_opt=1`，产生与真机一致的 0xc45 追加日志检查点。

首次扩展属性测试发现原实验模块缺少 F2FS 私有 xattr/ACL/security 编译选项。
`build-huawei-f2fs-cow.py` 已修正，要求底层内核具备对应通用 API，r2 模块通过测试。
没有伪造 `CONFIG_FS_ENCRYPTION`；当前 v13 主线内核仍不支持访问加密目录内容。

| 阶段 | 结果 |
|---|---|
| 华为创建 → 主线写入 → 华为读取并写入 → 主线再读 → 华为最终检查 | 5 阶段通过 |
| 每方 128 个小文件、8 MiB 数据文件、SHA-256、uid/gid/权限 | 往返一致 |
| user.mrr 与 security.selinux 扩展属性 | 往返一致；仅验证存储，不代表 SELinux 策略执行 |
| 空加密目录的 fscrypt v1 策略 | 华为各阶段读回一致；没有测试加密文件内容 |
| 各阶段卸载后的华为 fsck --dry-run | 返回 0，位图、计数与配额文件结构检查通过；未测试配额限额执行 |
| 主线 fsync 后强制终止 QEMU，再用华为内核恢复 | 小文件和 8 MiB 覆写文件均恢复，完整 SHA-256 通过 |

断电实验先 sync 建立检查点，再覆写 8 MiB 文件和小文件并分别 fsync，
在 guest 打印标记后由主机 SIGKILL QEMU，不卸载文件系统。
华为恢复日志实际记录了 `recover_inode`，数据块恢复数为 873 + 1018 + 157 = 2048，
对应 8 MiB 数据；原有文件、元数据验证和随后 fsck 均通过。
这验证了一个确定的 fsync 后崩溃点，**不覆盖随机写入中断、真实 UFS 断电或嵌套 ext4 的断电恢复**。
实验模块仍保留干净检查点限制；不能把本次华为内核恢复成功理解为主线已能自动恢复脏盘。

可复现入口：`prepare-qemu-fs-lab.sh`（仅新建实验目录）、
`refresh-qemu-fs-initramfs.sh`（刷新既有实验 initramfs）、`run-qemu-fs-stage.py`。
活动串口日志在 WSL ext4 中写入，关闭后复制到 Windows，避免 DrvFS 并发读写的 ENODATA。

证据均在 `out/desktop-v1/`：

- `qemu-vendor-append-create.log`、`qemu-mainline-append-write-r2.log`、
  `qemu-vendor-append-return-r2.log`、`qemu-mainline-append-return-r2.log`、`qemu-vendor-append-final-r2.log`。
- `qemu-mainline-crash-r2.log`、`qemu-vendor-recover-r2.log` 是小文件实验。
- `qemu-mainline-crash-blocks-r3.log`、`qemu-vendor-recover-blocks-r3.log` 是 8 MiB + 小文件实验。
  名为 crash-blocks-r2 的日志仍用了旧 initramfs，不作为大文件实验依据。
- r2 实验模块 SHA-256：`0cabc5cf5acedfe6cfdd4587ea331711ea460ea041222cdd88e233721aac1607`。
- QEMU 华为 Image SHA-256：`de7c9952ec7eeaf70c8800733a83c06d0ad59596c367f9e519527d2257f96d12`。
- QEMU 华为 config SHA-256：`00a8d5fd9e6a623de651484949ddc5cdf466e22b27991f938a06299c423677f0`。

## 触屏桌面改进（用户实测通过）

`configure-desktop-touch.sh` 设置 192 DPI、大面板/图标、文件管理器单击打开，
提供屏幕键盘开关与桌面入口；版本标记避免每次登录覆盖用户后续设置。
用户确认屏幕键盘可输入 `linux123`，界面大小合适。
构建脚本已集成首次登录自动配置，产物为
`out/desktop-v2/alpine-xfce-touch-aarch64.tar.gz`，SHA-256
`d888307b1f9c37bb281c7024c8173d87148627add53252539ae05f8bb7f88b51`。
这是桌面根文件系统归档，不是可直接刷入 boot/patch 的镜像。

本轮真机复查：uptime 约 2 小时 40 分钟，Xorg/Xfce/屏幕键盘仍运行，电池约 29.6°C；
userdata 块只读为 1、挂载为 ro。未重启、未刷写 boot/patch、未对真实 userdata 开放写入。
记录 `out/desktop-v2/live-status.txt`。当前桌面文件仍在 RAM，重启后不保留。

## 16 GiB 真机持久镜像安装（2026-11-11）

用户明确要求“**不用备份没必要**”，因此跳过整盘备份。此前只做了若干块的只读压缩抽样，
没有开始整盘复制。安装不会调整 GPT、格式化 userdata 或覆盖现有目录。

### 新增验证

在 QEMU 的 F2FS 内放置 128 MiB ext4 文件，主线内核向内层覆写 8 MiB 数据，
并执行编辑器式的临时文件 fsync、rename、父目录 fsync，然后强制停止虚拟机。
华为内核挂载时实际执行外层恢复和内层 `EXT4-fs: recovery complete`；旧文件哈希、
新数据哈希、设置内容、权限与两层文件系统检查通过。随后主线再次挂载检查通过。
证据：`qemu-mainline-nested-create.log`、`qemu-mainline-nested-crash.log`、
`qemu-vendor-nested-recover.log`、`qemu-mainline-nested-check.log`（在 desktop-v1）。
仍不代表所有断电时机或真实 UFS 失电都已覆盖。

`build-huawei-f2fs-userdata.py` 从验证过的 r2 源码生成单独安装模块，
保留原 COW 模块拒绝物理设备的限制。安装模块要求板型 `huawei,mrr-w29-va`、
磁盘 sda 的第 41 分区、start=26062848、size=219480064 个 512B 扇区、既定 UUID。
默认禁止 RW，显式 `enable_userdata_write=1` 才开放写入；仍保留 CRC、追加日志边界、
干净检查点和禁止 remount 的限制。QEMU 上拒绝非目标设备；真机先以 RO 加载、读取标签通过。
模块 SHA-256：`482c93f2969481631f634d2459c024623b3e770356245e2f81a3e2bbe873c966`。

### 已完成的真实写入

- 新目录 `/data/mrr-linux` 为 root:root、0700；`desktop.img` 为 root:root、0600。
  两者明确设置 `u:object_r:system_data_file:s0`。没有借用加密的 local 目录。
- 镜像 17179869184 字节，ext4 UUID `fe4a3f40-8676-45c7-b54e-cbc3c0760bb8`。
  初装完整镜像 SHA-256 `b0dd730ad066f8866186c2568dbb0946b0c810e61c077aacf762e77f44f00e50`；
  后续首次挂载、配置及文件保存会正常改变这个哈希，不应再把初装哈希当作当前状态。
- 压缩传输文件 `out/desktop-v2/desktop-16g.img.gz` 为 231304287 字节，SHA-256
  `80bc5bc31d761dccfb4bc4c27748deed7d6c84b82059cca665d47ddab48f99f4`。
- 解压写入后整文件 SHA-256 与主机一致；卸载 userdata、设置块只读，华为原版 fsck
  dry-run 返回 0，NAT/SIT/节点/文件/有效块及空闲段全部通过，干净 CP flags=0x45。
  安装脚本最终返回 `MRR_DESKTOP_IMAGE_INSTALLED`、`MRR_INSTALL_EXIT:0`。
- 真机写入 `Desktop/Persistence-check.txt`，内容 `MRR_PERSISTENCE_20261111_V1`，
  完整卸载内外层、解除 loop、重挂载后内容一致。桌面迁移到 `/run/mrr-desktop-image`，
  保留原 RAM 桌面的 home 设置；Xorg/Xfce 正常启动，约 15 GiB 可用。
- 写入/校验期间临时使用此前验证的低于 1 GHz 的调频上限，结束恢复 powersave 和原最大频率。
  电池温度约 30.2–31.5°C。未启用充电管理或休眠。
- 已增加正常退出流程：停止桌面进程、卸载内外层、解除 loop、设置 userdata 块只读后，
  在确认原厂完整 boot 哈希正确的条件下重启回 HarmonyOS。

真机证据位于 `out/desktop-v2/`：`preinstall-fsck-unmounted.txt`、`install-progress-6.txt`、
`live-persistence-remount.txt`、`persistent-desktop-start.txt`、`persistent-desktop-status.txt`。

v15 启动候选已加入持久镜像自动挂载、桌面、背光模块及退出控制，并通过原 ESP 检查。
v13 kernel/DTB、v8 UEFI 与 96 MiB 原厂回退内容不变。候选 patch SHA-256
`57d294a2109f7550ba2c190fc934ecd8d78dd2f4d4df214aba4301a9f775313e`，initramfs
`b2673b280d9dc6ac490ee3c5022f3ad0da40544fb2a18bbf5d92c7070dbcc484`。
记录时尚未刷入；实际重启验证结果必须另行追加。

### v15 真正重启往返通过；双系统菜单仍在开发

1. 正常退出 Linux 后 ADB 检测到 MRR-W29，`sys.boot_completed=1`；HarmonyOS userdata 约 21 GiB 已用、84 GiB 可用。
2. 直接刷入 v15 patch 与已验证 v8 UEFI boot，Fastboot 均 OKAY。启动后自动挂载既有镜像，Xorg/Xfce 运行，持久测试文件仍为原内容。
3. 用户确认“桌面正常，触控正常，能看到两个图标”。桌面退出请求通道随后再次成功回到 HarmonyOS，ADB 完成状态为 1。
4. v15 首次背光模块加载早于总线就绪，报 No such device；稍后在线加载成功，actual brightness=74。v16 改为等待两路 adapter 有界重试。
5. PM8xxx RTC 模块匹配当前 v13 vermagic 后在线加载成功，读到的是从 1970 起约 3216 万秒的硬件计数。未调用硬件设时；将 Windows UTC 与计数的配对保存在 Linux 镜像 `/etc/mrr-rtc-anchor`，启动按计数差换算 UTC，退出时保存新锚点。该校准恢复已经在线验证，v16 冷启动仍待验证。RTC 注册时内核会暂时将系统时钟设为计数日期，用户空间随后纠正。
6. 用户进一步要求开机 UEFI 菜单自由选择系统。v17-menu-test 基于 v16，增加原厂 Android 非 EFI 的直接启动实验入口，**仍保留原厂 boot 自动回退**。它不是已完成的永久双系统。原厂 kernel 解压后没有 MZ/EFI stub；SimpleInit 的原生 ARM 路径有高通 Android 启动未解决注释，必须实机验证。v17 已刷入进行菜单测试，结果待补充。

关键记录：`out/candidate-v15/first-boot.txt`、`rtc-live-read.txt`、`rtc-anchor-verified.txt`、
`desktop-return-action.txt`；v16 和 v17 的候选产物及刷写记录各在对应目录。

## 尚待完成

- 验证 HarmonyOS 启动及其对新目录的保留行为；系统清理、升级和恢复出厂设置不是本轮测试覆盖范围。
- 完成 v15 冷启动与持久文件复核；当前自动回退 UEFI 仍会恢复原厂 boot，不能声称已有永久双系统选择菜单。
- 屏幕键盘和缩放已通过用户确认；GPU、网络、音频、充电、休眠仍是独立驱动工作。

实验 COW 模块仍不得用于实际 userdata，也不得把旧快照合并回原分区。
实际安装使用单独、显式启用且限定本机分区的模块；异常脏检查点仍应先由 HarmonyOS 恢复。
