# Arch 分支真机验证记录（2026-11-20）

> **⚠️ 显示相关章节已过时。** 本文写作时（2026-11-20）显示仍是
> `simpledrmdrmfb`、GPU 与 display 分属两个 DRM 设备、拖尾问题仍在。
> 此后原生 AUO OTM1901A 双 DSI 面板驱动上线，`separate_gpu_kms` 参数改名废弃，
> 两个设备合回一个，simpledrm 不再参与出图。本文第 204、562、650、686 行
> 涉及 simpledrm / 残影的判断请以
> [显示链路收口记录](display-panel-otm1901a-verified.md) 为准；
> 启动链路、门控、seat 交接等其余结论仍然有效。

设备：MatePad Pro MRR-W29（SM8250），当前运行
`7.2.0-g9814fb2a88ea-dirty` 内核 + stable-v2 initramfs 诊断 shell。
通道：USB gadget 串口 `COM27`，115200。

## 1. 结论

initramfs 侧的完整启动链路（识别 userdata → 载入 f2fs 写入模块 → 读写挂载 →
loop/ext4 → 标记校验 → switch 预检 → 门控翻转 → 失败回滚）**已在真机逐项通过**，
证据在 `logs/verify/`。

尚未在真机完成的一项，是结构性限制而不是脚本问题：

| 未验证项 | 阻塞原因 |
|---|---|
| `switch_root` → systemd 成为 PID 1 | 当前 initramfs 的 PID 1 是 `/bin/sh /init`，诊断 shell 是它 `while` 循环拉起的子进程（PID 262）。`switch_root` 检查 `getpid()==1`，从子 shell 调用必然被拒；systemd 也必须是 PID 1，所以“手动 chroot 再启动”这条路不成立。只能刷入 v2 initramfs。 |

2026-11-20 补充：1.16 GB 镜像已通过串口传入并**安装到 userdata**
（`mrr-linux/arch-root.img`，16 GiB，解压后 SHA-256 与主机一致），
重新挂载后 `loop0` / `LABEL=ARCHROOT` / marker / `sbin/init -> systemd` /
switch dry-run 全部通过（证据 `logs/verify/28`–`31`）。

真机暴露出一个**会直接让 Arch 分支无法启动的缺陷**（第 4 节），已修复并加了构建期断言。

## 2. 传输通道实测

> **2026-11-20 修订。** 本节初稿把串口判为 4 KiB/s，并据此得出“必须换 WiFi 或
> 走一次 fastboot 中转”的结论。那是**测量错误**：旧脚本把完成标记写成
> `MRRX<hex>`，而设备实际回的是裸 16 位十六进制，标记永远匹配不上，每次都在
> `--timeout` 处返回，于是 `300 s` 这个超时值被当成了传输耗时。修正标记、改为
> 分段校验后，同一条通道的实测吞吐如下。

| 通道 | 实测 | 结论 |
|---|---|---|
| USB 串口（`g_serial`，`current_speed=high-speed`） | 1.16 GB 用时 **13.1 min**，平均 1.4 MiB/s、峰值 3.3 MiB/s；设备侧 SHA-256 与主机逐字节一致 | 可用 |
| configfs mass storage | 内核有 `USB_CONFIGFS_MASS_STORAGE`，但 UDC 被**内建** `CONFIG_USB_G_SERIAL=y` 占用，configfs 无法接管同一个 UDC | 换 gadget 会中断控制台，且需重编内核，不采用 |
| USB 主机模式读 U 盘 | `CONFIG_USB_STORAGE=y`、`VFAT=y` 都在，但 dts 端口固定为 peripheral，`/sys/class/usb_role`、`/sys/class/typec` 均不存在 | 需要改 dts/内核，不采用 |
| WiFi | `phy0`、`wlan0` 存在，ath11k/QCA6390 固件已加载；但 initramfs 内**没有** `iw`/`wpa_supplicant` | 不必要 |

**为什么是 1–3 MiB/s 而不是 USB 2.0 的 60 MB/s**：480 Mbps 是总线原始线速，
bulk 传输的实际上限约 35–40 MB/s，而那是 U 盘（mass storage）协议的水平。
CDC-ACM 虚拟串口有三层损耗：`g_serial` 的 bulk 缓冲是内核常量
`GS_BULK_BUFFER_SIZE` = 8 KiB、一个 URB 发完等 completion 才发下一个；
Windows `usbser.sys` 对大块 write 分片同步提交；本次协议还叠了 base64 的 +33%。
实测还有一个现象：前 8% 能到 3.3 MiB/s，之后逐步降到 1.1 MiB/s 并稳定，
说明瓶颈出在主机侧的发送队列而不是链路本身。1.4 MiB/s 的平均值约相当于
1.9 MiB/s 线上速率，是这套驱动栈上的合理水平。

协议用 base64 文本流 + 设备侧 `base64 -d`，按 32 MiB 分段：每段独立落盘、
设备侧算 SHA-256、通过后追加到目标文件再删段，失败只重传该段；中断后用
`--offset <已有字节数>` 精确续传，续传前先校验设备文件长度。分段的意义在于
1.16 GB 不必因为一次中断从头再来——本次实测就中断过一次，从 288 MiB 处续上。

## 3. 真机验证通过项

测试镜像是一个 16 MiB 的 ext4（真实 UUID/label/marker + 真 systemd 二进制），
命名为 `arch-selftest.img`、放在 `/data/mrr-linux/` 下，**测完即删除**；
它只能验证挂载与预检链路，不能启动。`desktop.img` 全程未被触碰。

| # | 项目 | 结果 | 证据 |
|---|---|---|---|
| 1 | 6 个钩子脚本推送到 `/bin/mrr-*` 并 `sh -n` | 全部 ok，SHA-256 与主机一致 | `10-preflight.txt` |
| 2 | 设备侧工具齐备（mountpoint/losetup/blkid/blockdev/stat/od/gunzip） | 全部存在 | `10-preflight.txt` |
| 3 | userdata 识别（start=26062848、size=219480064、PARTNAME、UUID） | 命中 `/dev/sda41` | `13-modload.txt` |
| 4 | `f2fs_mrr_userdata` 加载 + `enable_userdata_write=1` | 加载成功（495616 字节） | `13-modload.txt` |
| 5 | userdata 读写挂载 | 104.7 GiB、21.6 GiB 已用、83 GiB 可用 | `14-userdata-rw.txt` |
| 6 | 镜像缺失时的失败路径 | 报 `arch-selftest.img missing`，自动卸载并恢复 `blockdev --setro`，无残留 loop | `13-modload.txt` |
| 7 | 镜像写入 F2FS | 16 MiB 写入后整文件 SHA-256 与主机一致；`desktop.img` 完好 | `15-install-selftest.txt` |
| 8 | loop + blkid + ext4 + marker | `LABEL="ARCHROOT"`、UUID 匹配、`/etc/mrr-arch-image=MRR_ARCH_IMAGE_V1` | `16-mount-switch-dryrun.txt` |
| 9 | `mrr-switch-to-arch` 预检（含 aarch64 ELF、systemd、os-release） | 全部通过（`MRR_ARCH_DRY_RUN=1`） | `16-mount-switch-dryrun.txt` |
| 10 | 门控 `mrr-arch-boot status/enable/disable` | 三次操作均正确写入/读取 `/data/mrr-linux/arch-boot.cfg` | `17-gate-startarch.txt` |
| 11 | 启动入口 `mrr-start-arch`（门控 disabled） | 挂载 → 读门控 → 记录 "arch boot is disabled" → 干净退出（rc=1） | `17-gate-startarch.txt` |
| 12 | 清理后状态 | 仅剩 `desktop.img`；userdata `ro=1`；无 loop 设备 | `18-cleanup.txt` |

设备侧还确认：`/run` 有 3.4 GiB tmpfs、内存 7.7 GB，足够中转一个 1.16 GB 的 gz
（若通道可用）。

## 4. 真机发现的五处缺陷

### 4.1 模块 vermagic 与运行内核不一致（会导致 Arch 完全无法启动）

`/lib/modules/f2fs_mrr_userdata.ko` 的 vermagic 是
`7.2.0-g71f4068cb254-dirty`，设备跑的却是 `7.2.0-g9814fb2a88ea-dirty`：

```
f2fs_mrr_ro: version magic '7.2.0-g71f4068cb254-dirty SMP preempt mod_unload aarch64'
             should be '7.2.0-g9814fb2a88ea-dirty SMP preempt mod_unload aarch64'
insmod: can't insert '/lib/modules/f2fs_mrr_userdata.ko': invalid module format
```

后果是 `mrr-mount-arch` 在第一步就失败，userdata 根本挂不上——离线校验
（`verify-arch-image.sh` 之类）完全看不到这个问题，因为镜像本身是对的。

修复：按当前内核重建模块。复用已打补丁的 r7 源码，只换内核构建树
（`include/generated/utsrelease.h` 决定 vermagic），并用
`CONFIG_F2FS_FS=m` 强制外部模块构建（该内核 `.config` 里 `CONFIG_F2FS_FS` 未设置，
`obj-$(CONFIG_F2FS_FS)` 为空，第一次重建只跑 modpost、不产出 .ko）：

```
make -C <build-dir> M=<f2fs 源码> ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     CONFIG_F2FS_FS=m CONFIG_F2FS_FS_XATTR=y CONFIG_F2FS_FS_POSIX_ACL=y modules
```

产物：`out/verify/f2fs_mrr_userdata.ko`（775848 字节，
SHA-256 `a32748544abf9a7f9e9f346a63660657c0f128e65017896875ff252cd6f3fce7`），
vermagic 已是 `7.2.0-g9814fb2a88ea-dirty`。推到设备后 `insmod` 成功。

### 4.2 其它项目模块仍是旧版本

同一块设备上各模块的 vermagic 并不统一：

| 模块 | vermagic | Arch 路径是否需要 |
|---|---|---|
| `f2fs_mrr_userdata` | 9814（重建后） | 需要 |
| `rtc-pm8xxx` | 9814 | 需要 |
| `mrr_gt7382` | 9814 | 需要（触控） |
| `f2fs_mrr_ro`、`overlay`、`quota_*`、`mrr_backlight_bus`、`mrr_rt8555` | 71f4（旧） | 不需要（only Alpine 桌面子 shell） |

`mrr-start-arch` 里 `insmod mrr_backlight_bus` 失败只降级为
"backlight probe failed; firmware brightness stays in use"，不影响 Arch 启动；
`overlay` 等失败只影响被跳过的 Alpine 桌面子 shell。

### 4.3 `os-release` 是 `ID=archarm`，原来的检查靠前缀侥幸通过

ALARM 的 `/etc/os-release` 写的是 `ID=archarm`（上游 Arch 才是 `ID=arch`）。
原检查 `grep -q '^ID=arch'` 之所以通过，是因为 `ID=archarm` 以 `ID=arch` 开头——
前缀匹配，对 `ID=archfoo` 也会放行。已改为 `grep -qxE 'ID=(arch|archarm)'`。

### 4.4 运行期 marker 校验按整文件比较，真实镜像必然挂不上

`mrr-mount-arch` 用 `marker=$(cat ...); [ "$marker" = "$ARCH_IMAGE_MARKER" ]`
比较整个文件，而构建时写入的 `/etc/mrr-arch-image` 是四行：

```
MRR_ARCH_IMAGE_V1
stage=base
built=2026-11-19T14:31:33Z
base=ArchLinuxARM-aarch64-latest.tar.gz sha256=42a4eeaa...
```

于是真实镜像报 `marker invalid: 'MRR_ARCH_IMAGE_V1\nstage=base\n...'`。
上一轮用 16 MiB 自测镜像验证时没有暴露，是因为那个镜像的 marker 只写了一行。
`verify-arch-image.sh` 一直用 `head -1`，所以离线校验全 PASS——两边的契约
不一致，只有真实镜像能发现。已改为 `head -1`。

### 4.5 `f2fs_mrr_ro` 不可用时，安装脚本收尾报 `No such device`

`mrr-install-arch` 装完镜像后要卸载写挂载、重挂只读。它加载只读模块
（`f2fs_mrr_ro`，同样是旧 vermagic）、用 `|| true` 吞掉失败，随后
`mount -t mrr_f2fs_ro` 因文件系统类型不存在而报：

```
mount: mounting /dev/sda41 on /run/android-data-ro failed: No such device
MRR_ARCH_INSTALL_FAILED: cannot remount userdata read-only
```

镜像其实已经装好（`arch-root.img.partial: OK` 之后才走到这一步），但这个错误
很容易被误读成设备故障。已改为：只读模块加载失败时回退到写模块的只读挂载
（`mrr_f2fs_userdata` + `-o ro`），与日常挂载路径一致。

## 5. 交付物变化

| 文件 | 变化 |
|---|---|
| `scripts/build-arch-initramfs.sh` | 新增"内核模块配对"段：把 `f2fs_mrr_userdata`/`rtc-pm8xxx`/`mrr_gt7382` 列为 critical，版本不一致直接失败；可选模块仅告警；新增 `ARCH_MODULE_DIR` 注入按内核重建的 `.ko`；版本写入 `/etc/mrr-arch-kernel-release` |
| `config/arch-image.conf` | 新增 `ARCH_KERNEL_RELEASE`（填 `uname -r` 即变为硬校验） |
| `scripts/switch-to-arch.sh` | `os-release` 检查改为整行精确匹配 |
| `scripts/serial-script.py` | 新增：把一段 shell 脚本通过串口执行并保存原始记录（本次全部证据由它产生） |
| `out/arch-v1/initramfs-arch-v2.img` | 28.9 MB / 985 条目，内含按 9814 内核重建的 f2fs 模块，`/etc/mrr-arch-kernel-release` = `7.2.0-g9814fb2a88ea-dirty` |
| `out/verify/` | 重建的 f2fs 模块、自测镜像与其 SHA-256 |

`initramfs-arch-v1.img` 保留不动，但**不要**再用于这个内核：它的 f2fs 模块是 71f4。

## 6. 复现步骤

```powershell
# 串口执行一段 shell（自动加标记、保存 .raw 原始流）
python scripts\serial-script.py --port COM27 --script <script.sh> --output logs\verify\x.txt

# 推送单个文件（base64 + 设备端 sha256sum 校验）
python .scratch\b64push.py --source out\verify\f2fs_mrr_userdata.ko.gz `
       --destination /run/f2fs-9814.ko.gz
```

设备侧（诊断 shell 内）：

```sh
gunzip -c /run/f2fs-9814.ko.gz > /lib/modules/f2fs_mrr_userdata.ko
insmod /lib/modules/f2fs_mrr_userdata.ko enable_userdata_write=1
MRR_ARCH_USERDATA_ONLY=1 /bin/mrr-mount-arch      # 只挂 F2FS，供安装/门控
/bin/mrr-mount-arch                                # 完整挂载 + 校验
MRR_ARCH_DRY_RUN=1 /bin/mrr-switch-to-arch         # 切换前预检
/bin/mrr-unmount-arch                              # 卸载并恢复块只读
```

## 7. 下一步（需要授权或外部条件）

1. **刷写启动载荷（arch-v3 包已就绪，等待授权）**：`out/arch-flash-arch-v3/`
   把内核 + `initramfs-arch-v3.img` + DTB 打成 FIT，只替换 v17 的 ramdisk，
   其余字节不动；刷入后仍需在诊断 shell 里 `mrr-arch-boot enable-oneshot`
   才会尝试交接 PID 1。细节见第 9 节。
2. 桌面（Weston/Plasma）不在本轮范围：面板原生 DRM 驱动仍 `disabled`，
   显示走 simpledrm，msm→simpledrm 的跨设备呈现路径在 Xorg 下已知留残影。

## 8. 证据文件

`logs/verify/` 下按序号排列，`.txt` 是去掉串口回显与标记后的净输出，
`.raw` 是完整原始流：

| 文件 | 内容 |
|---|---|
| `01-state.txt` | 设备当前系统与 cmdline（含 `root=PARTLABEL=archroot` 遗留） |
| `02-initramfs.txt` | 旧 initramfs 的 `/init` 与已有 mrr 脚本 |
| `03-storage.txt` | 分区表与容量 |
| `04-gadget.txt` | gadget/网络/f2fs 模块位置 |
| `05-receiver.txt` | 缺少 `mrr-serial-receive`、内存与 `/run` 容量 |
| `07-applets.txt` | busybox 能力（base64/sha256sum/gzip/dd） |
| `08-usbstack.txt` | configfs/gadget/vfat/role-switch 现状 |
| `09-wifi.txt` | phy0 与 ath11k 固件、缺失的无线工具 |
| `10-preflight.txt` | 脚本推送、语法、工具、缺镜像失败路径 |
| `11-vermagic.txt` / `12-modfail.txt` | vermagic 不匹配的完整证据 |
| `13-modload.txt` | 重建模块加载 + userdata 识别 + 回滚 |
| `14-userdata-rw.txt` | 读写挂载与容量 |
| `15-install-selftest.txt` | 镜像写入 F2FS、哈希比对、卸载 |
| `16-mount-switch-dryrun.txt` | loop/ext4/marker/switch 预检 |
| `17-gate-startarch.txt` | 门控三态与启动入口 |
| `18-cleanup.txt` | 清理后的干净状态 |
| `19-module-pairing.txt` | 全设备模块 vermagic 对照表 |

## 9. 刷机包 arch-v3（2026-11-20 构建，未刷入）

目标只有一个：让 `switch_root` 真正执行一次，看 systemd 是否成为 PID 1。
v2 initramfs 的功能已在真机验证过，但当时没有刷写通道；现在把 ramdisk 换进
已经跑通的 v17 启动载荷里，改动面压到最小。

### 9.1 组成与差异

| 项 | 取值 | 与 v17 的关系 |
|---|---|---|
| 内核 | `Image-mrr-w29`，`7.2.0-g9814fb2a88ea-dirty` | FIT 里的 gzip 块**逐字节复用** v17 的（`9de1b14d…`），不是重新压缩 |
| DTB | `sm8250-…-gravity-v10-vibrator.dtb` | 完全相同（`b03523e8…`） |
| ramdisk | `initramfs-arch-v3.img`，956 条目 | v17 的 948 条目 + 8 个 Arch 文件，`/init` 插入钩子 |
| 前 32 MiB | 原样复制 | ANDROID! 头与 UEFI/ESP 阶段不动，`cmp` 校验一致 |
| FIT | 39 697 344 字节，偏移 `0x2000000` | 尾部 27 MB 为全零填充，无旧 FIT 残留 |

initramfs 的差异是**加法的**，由 `scripts/inspect-initramfs.py diff` 逐条比对：

```
added (8)   bin/mrr-{mount,unmount,switch-to,start,install}-arch, bin/mrr-arch-boot,
            etc/arch-image.conf, etc/mrr-arch-kernel-release
removed (0)
changed (2) init 2766->3115（钩子）, lib/modules/f2fs_mrr_userdata.ko 5441368->775848（9814 重建）
```

基座选 v17 而不是 stable-v2，是因为 v17 的 ramdisk 里有陀螺仪版
`/bin/mrr-ssc-gravity`；从 stable-v2 起建会把这个传感器客户端悄悄退回旧版。
基线里的 `rtc-pm8xxx`、`mrr_gt7382` 本来就是 9814，注入后内容未变，
只有 `f2fs_mrr_userdata` 从 71f4 换成按 9814 重建的版本。

### 9.2 首测不会再进启动死循环

`mrr-arch-boot enable-oneshot` 写入 `ARCH_BOOT=enabled` + `ARCH_BOOT_ONESHOT=1`；
`mrr-start-arch` 在交接前把门控改回 `disabled`，所以：

- 交接成功：Arch 起来，下次重启自动回到诊断 shell；
- 交接失败：本次卡住，下次上电直接回诊断 shell，不用刷机救。

串口证据链也预置好了：Arch 镜像带 `70-mrr-console.rules`
（`ttyGS0`/`ttyMSM0` 触发 `serial-getty@`）、`getty@tty1`、journald
`Storage=persistent`。`ttyGS0` 的 udev 触发从未在真机跑过，所以 arm 脚本
额外补了两个 `getty.target.wants` 符号链接作为兜底。

### 9.3 校验

`python scripts/inspect-fit.py out/arch-flash-arch-v3/recovery-arch-v3.img --offset 0x2000000`
逐段比对：kernel/ramdisk/dtb 的 sha256 与包内文件一致，FIT 内部 `hash-1`
节点与实算一致，尾部填充全零（证据 `logs/verify/arch-v3-fit.txt`）。
`recovery_vbmeta` 与 v17 相同（`fa71290a…`），可直接回滚。

### 9.4 执行顺序（需授权）

1. 刷写：先跑 `scripts/flash-arch-v3.ps1` 确认哈希与回滚件，再加
   `-ConfirmFlash -Reboot` 实际写入。
2. 设备回到诊断 shell 后，串口执行 `.scratch/arch-v3-arm.sh`
   （挂载 / 补 getty 符号链接 / switch 预检 / 装 one-shot 门控）。
3. 重启，等串口出现 Arch getty，再执行 `.scratch/arch-v3-check.sh` 取证。

回滚：用 `scripts/flash-gravity-v17-hall-gyro-r2.ps1 -ConfirmFlash`
重刷 `out/gravity-v17-hall-gyro-r2`。

## 10. 刷写中断事故与 USB 端点卡死（2026-11-20）

首次执行 `flash-arch-v3.ps1 -ConfirmFlash -Reboot` **失败**，且把 fastboot 的
USB 端点留在半途。记录原因与恢复路径，避免重复踩坑。

### 10.1 根因：PowerShell 的 stderr 策略会枪杀正在传输的 fastboot

脚本里 `$ErrorActionPreference = 'Stop'`，而 fastboot 把 `Sending 'recovery'
(98304 KB) OKAY` 这类进度写到 **stderr**。PS 5.1 会把原生命令的 stderr 当作
`NativeCommandError` 抛出，**在 fastboot 进程还在跑的时候就展开脚本**。于是：

1. `Sending` 已 OKAY，但 `Writing 'recovery'` 没下发；
2. `recovery_vbmeta` 完全没写；
3. fastboot 被留在一次未完成的事务里，设备侧 gadget 的 bulk-out 端点从此挂死。

### 10.2 卡死的特征

| 现象 | 含义 |
|---|---|
| `fastboot devices` 仍列出序列号 | EP0 控制传输正常，枚举没坏 |
| `getvar` / `flash` / 连 `reboot` 都 5 s 超时 | bulk 管道挂死，任何命令都进不去 |
| libusb `reset()` 返回 OK 但 `bus/addr` 不变 | WinUSB 只是 abort 管道，不做端口复位 |
| `clear_halt` 报 `Entity not found` | Google 驱动暴露的端点句柄不可用 |

结论：**设备侧 ABL 的主循环卡在等一次永远不会到达的 bulk 传输**，主机侧没有
非管理员手段能让它恢复。`pnputil /restart-device`、`IOCTL_USB_HUB_CYCLE_PORT`
都要管理员令牌；当前会话即使绕过沙箱也仍是 `elevated=False`。

### 10.3 两个脚本已修好

`scripts/flash-arch-v3.ps1` 与 `scripts/flash-gravity-v17-hall-gyro-r2.ps1`
都改成 `Invoke-Fastboot` 包装：局部把 `$ErrorActionPreference` 降为
`Continue`、`2>&1` 合并 stderr、**跑完再检查 `$LASTEXITCODE`**。fastboot
不再可能被中途枪杀。

### 10.4 恢复路径

优先级从低风险到高风险：

1. **拔插 USB 线**（同一端口）。总线复位后 ABL 的 USB 任务通常能重新初始化。
2. **长按电源 15–20 s 强制断电**，再进 fastboot 重刷。
3. 管理员终端执行 `scripts/usb-port-cycle.py --cycle`，对设备所在端口做
   `IOCTL_USB_HUB_CYCLE_PORT`（等价于拔插，但需要管理员权限）。

分区状态是安全的：fastboot 先 download 到内存再下发写入，三次失败都停在
download 阶段；即便首次中断时写入已经开始，最坏也是 `recovery` 内容不完整，
只要还能进 fastboot 就能重刷，不会变砖。`recovery_vbmeta` 未被触碰，且与 v17
逐字节相同（`fa71290a…`，verification disabled），不存在 AVB 拦截。

## 11. 刷入成功后的两个连带故障（2026-11-20 12:20）

拔插 USB 后刷写一次通过：`recovery` 与 `recovery_vbmeta` 均 `Writing OKAY`，
设备重启进入 v17 桌面路径。但随后暴露两个独立缺陷。

### 11.1 触摸丢失：Xorg 设备节点被写死且无法自愈

现象：Xfce 桌面起来但完全无触摸。

根因链：

1. 镜像里 `xorg-mrr.conf` 的 `Option "Device"` 是**硬编码的 `/dev/input/event3`**，
   不是脚本期望的占位符 `/dev/input/mrr-touch`。
2. `mrr-start-desktop` 的 `sed -i "s@/dev/input/mrr-touch@$touchdev@"` 因此永远匹配
   不上，无法重新解析；`xorg-mrr-gpu.conf` 又由 `xorg-mrr.conf` 在每次启动时
   **重新生成**（`prebuilt_gpu=0`），把它覆盖回去。
3. 输入设备编号本身不稳定：本机先后观察到耳机插孔占据 `event3`、`gpio-keys`
   占据 `event2`/`event3`，GT7382 在 `event4`。写死即等于赌运气。

后果：Xorg 把耳机插孔的 `event3` 当成 `MRRTouch`，日志里是
`(type: KEYBOARD)`；真正的 GT7382 被 `AutoAddDevices false` 挡掉。

修复后同一处日志变为：

```
event4 - MRR-W29 GT7382 diagnostic touch: is tagged by udev as: Touchscreen
Adding extended input device "MRRTouch" (type: TOUCHSCREEN, id 6)
```

`scripts/start-desktop-ram.sh` 已改为对 `$base_xorg` 追加一条
`Option "Device" "/dev/input/event[0-9]*"` 的重写，使每次启动都把上一次解析出的
节点重新对齐。**该脚本在 initramfs 内，需随下一次打包生效。**

### 11.2 userdata 可写挂载失败（-117），兜底又因模块过期失效

强制重启（`reboot -f`，userdata 处于 RW 挂载中）之后，可写 f2fs 驱动报：

```
F2FS-fs (sda41): MRR append journal failed -117
F2FS-fs (sda41): MRR userdata build_curseg failed: -117
Failed to initialize F2FS segment manager (-117)
```

`-117` 是 `EUCLEAN`，属于 `docs/userdata-mount-fallback.md` 记录的已知兼容性
问题，但这次连**兜底路径也断了**：`f2fs_mrr_ro.ko` 与 `overlay.ko` 的 vermagic
是 `7.2.0-g71f4068cb254-dirty`，与运行内核 `9814fb2a88ea` 不匹配，`insmod` 直接
`invalid module format`，于是桌面完全起不来。

处置（已在真机完成）：

| 步骤 | 结果 |
|---|---|
| `build-huawei-f2fs-ro.py` 以 9814 树重建只读模块 | `out/verify/f2fs_mrr_ro-9814.ko`，5 224 768 B |
| 用 `fs/overlayfs` 重建 `overlay.ko` | `out/verify/overlay-9814.ko`，1 249 024 B |
| 串口推送 + `sha256` 比对 | 两件均字节一致（约 3 MiB/s） |
| 覆盖 `/lib/modules/` 后重跑 `mrr-start-persistent` | 桌面恢复，`start_rc=0` |

当前存储形态（与 v37 文档一致）：

```
/dev/sda41  /run/android-data-rw     mrr_f2fs_ro  ro
/dev/loop0  /run/mrr-desktop-lower   ext4         ro
mrr-desktop-tmp  /run/mrr-desktop-tmp  tmpfs      rw
overlay     /run/mrr-desktop-image   overlay      rw
```

**代价**：桌面改动只存在 RAM，重启即失；`arch-root.img` 也只能只读访问，
`switch_root` 暂时不可行。恢复 Arch 验证的前提是先让 userdata 恢复可写。

教训：在 userdata 处于 RW 挂载时**不能** `reboot -f`；应走 `umount` 或
`reboot` 让驱动写完 checkpoint。这次 -117 很可能就是强制重启造成的可恢复性
丢失。

## 10. arch-v4：触摸与 userdata 的永久修复（2026-11-20，已刷入并验证）

arch-v3 把 Arch 分支带进了设备，但有三处修复只活在 RAM 里：触摸配置的
重解析、只读兜底的两个模块、以及可写 f2fs 模块的拒绝条件。arch-v4 把这些
写进 FIT，并已在真机完成冷启动验证。

### 10.1 为什么触摸会丢（真实根因）

`mrr-start-desktop` 里只有一句 `sed s@/dev/input/mrr-touch@$touchdev@`。
第一次开机它把占位符替换成当时的 `event3` 并**写回 desktop.img**，此后
占位符不复存在，设备节点永久冻结。而本机的输入编号不稳定：

| 启动 | event2 | event3 | event4 |
|---|---|---|---|
| 第一次 | 耳机孔 | gpio-keys | **GT7382** |
| 第二次 | gpio-keys | **GT7382** | 耳机孔 |

冻结成 `event3` 之后，Xorg 会把 gpio-keys 当成 `MRRTouch`（日志里
`type: KEYBOARD`），真正的触摸设备被 `AutoAddDevices false` 挡掉。

修复是在原 sed 之后补一条**重解析**，每次启动都把已写死的 `eventN`
改回真实节点：

```sh
sed -i "s@Option \"Device\" \"/dev/input/event[0-9][0-9]*\"@Option \"Device\" \"$touchdev\"@" "$base_xorg"
```

### 10.2 触摸的硬验证（不是"碰巧对了"）

把两个 Xorg 配置故意写死成错误的 `event3`（当时 `event3` 是 gpio-keys），
再冷启动。重启后输入编号恰好轮转到 `event3 = GT7382`、`event4 = 耳机孔`：

```
MRR desktop: touchscreen=/dev/input/event3
event3 - MRR-W29 GT7382 diagnostic touch: is tagged by udev as: Touchscreen
XINPUT: Adding extended input device "MRRTouch" (type: TOUCHSCREEN, id 6)
```

配置被脚本从 `event4` 纠正为 `event3`。**编号在两个方向上都变过，触摸都正确**，
说明修复不依赖某次枚举顺序。

### 10.3 userdata 为什么一直只读（-117 的真正来源）

设备日志把 checkpoint 状态完整打出来了：

```
MRR userdata CP flags=0x1044 pack=4 nat_journal=38 sit_journal=6 readonly=0
MRR append reject flags=0x1044 pack=4 append=0 blks_per_seg=512
MRR append journal failed -117
```

`0x1044` 不含 `CP_UMOUNT_FLAG`，且 `append=0`。原判定是"必须干净卸载，
或者有 append 块"，两者都不满足就返回 `-EFSCORRUPTED`。但 mainline f2fs
对非干净 checkpoint 本来就走 roll-forward 恢复，这个前置条件过严。

版本演进：
- r7（11-13）：放宽为 `(flags & CP_UMOUNT_FLAG) || append` —— 只救 append 非零的情况，本机 `append=0` 仍被拒；
- **r8**：删除 clean-umount 前置条件，只保留块数边界与 journal 计数校验。

r8 实测（同一分区，未格式化、未 fsck）：

```
MRR append: unclean checkpoint without append blocks, relying on roll-forward flags=0x1044
MRR userdata curseg restored nat=38 sit=6
f2fs_recover_fsync_data: recovery fsync data, check_only: 0
Mounted with checkpoint version = 38bae795
RW_MOUNT_OK / WRITE_OK
```

冷启动后同样是 `mrr_f2fs_userdata rw`，写入验证通过。
HarmonyOS 数据未被改动，只是走完了 f2fs 自己的恢复流程。

### 10.4 包内容与校验

| 项 | 取值 |
|---|---|
| 内核 gzip 块 | v17 原样复用 `9de1b14d…` |
| DTB | `b03523e8…` |
| ramdisk | `371698a5…`，956 条目 |
| recovery | `ede5d994…`，96 MiB |
| FIT | 40 747 792 B @ `0x2000000`，尾部全零 |
| vbmeta | `fa71290a…`，与 v17 逐字节相同 |

ramdisk 相对 v17 的变化：`/init` 加 Arch 钩子、8 个 Arch 脚本、`mrr-start-desktop`
换成含重解析的版本、`f2fs_mrr_userdata.ko` 换 r8、`f2fs_mrr_ro.ko` 与
`overlay.ko` 换 9814 重建版。`scripts/inspect-initramfs.py diff` 与
`scripts/inspect-fit.py` 的输出存于 `logs/verify/arch-v4-*.txt`。

### 10.5 仍然存在的次要缺口

`quota_tree.ko`、`quota_v2.ko`、`mrr_backlight_bus.ko` 仍是
`7.2.0-g71f4068cb254`，加载时报 vermagic 不匹配。它们不是桌面启动的必需项
（quota 被跳过，背光走默认），但要恢复 quota 统计与背光调节，需要按 9814
重建这三个模块后打进下一个包。

## 11. Arch 真机启动：systemd 成为 PID 1（2026-11-20）

`mrr-arch-boot enable-oneshot` + 重启后，串口在 40 秒内出现 Arch 的登录提示，
`switch_root` 与 systemd 接管全部通过：

```
Arch Linux ARM 7.2.0-g9814fb2a88ea-dirty (ttyGS0)

mrr-w29 login: root
[root@mrr-w29 ~]#
```

串口取证（`logs/verify/arch-login.txt`）：

| 判据 | 实测 |
|---|---|
| PID 1 | `cat /proc/1/comm` → `systemd` |
| systemd 版本 | `systemd 262 (262.2-1-arch)` |
| 系统状态 | `systemctl is-system-running` → `running` |
| 失败单元 | `systemctl --failed` → `0 loaded units listed` |
| 串口 console | `serial-getty@ttyGS0` → `active` |
| 内核 | `7.2.0-g9814fb2a88ea-dirty`（与 initramfs 内模块配对） |
| 根文件系统 | `/dev/loop0 16G 2.5G 13G 17% /`，ext4 on `arch-root.img` |
| 基础服务 | `systemd-udevd`、`systemd-journald` 均 `active` |

这解决了两件事：

1. **PID 1 交接成立。** 之前诊断 shell 是 `/bin/sh /init` 的子进程，`switch_root`
   必须由 PID 1 执行；现在 `/init` 的钩子在 PID 1 内 `exec mrr-switch-to-arch`，
   systemd 顺利接班，`/dev /proc /sys` 随之迁移。
2. **门控与回退按设计工作。** one-shot 在交接前把 `ARCH_BOOT` 改回 `disabled`，
   所以这次 Arch 启动后任意重启都会回到诊断 shell / Xfce 桌面，不会形成启动死循环。

### 11.1 一个操作陷阱

`mrr-arch-boot` 拒绝在 `/run/android-data-rw` 已挂载时写入门控（防止与桌面会话
抢同一分区）。所以正确顺序是：

```sh
/bin/mrr-stop-desktop /run/mrr-desktop-image
# 逐个 umount 子挂载，主挂载 busy 时用 -l，然后 losetup -d
/bin/mrr-unmount-desktop
umount /run/android-data-rw
/bin/mrr-arch-boot enable-oneshot     # 它自己以 maintenance 模式挂 userdata
reboot -f
```

另外：诊断 shell 里直接 `reboot` 有时不生效（uptime 不归零），
要先停桌面/卸载再 `reboot -f`。

### 11.2 下一步：桌面载荷

Arch base 镜像里没有图形栈（`plasma`/`kf6`/`qt6`/`weston` 计数均为 0），
`/dev/dri` 的 `card0`、`card1`、`renderD128` 都在，显示仍是 `simpledrmdrmfb`。
桌面阶段要把 `out/arch-v1/arch-desktop-rootfs.tar.gz`（2.5 GB，解压 6.3 GiB，
776 包）装进 `arch-root.img`，然后按 `docs/arch-desktop-stage.md` 走三道闸门：

```sh
mrr-gpu-check            # 必须是 FD650/Freedreno，不能是 llvmpipe
mrr-weston --gate 60     # 60 秒存活 + 无新 GPU fault
mrr-desktop-mode enable  # 有戳才允许 graphical.target
```

设备侧无 USB 网络（内核未带 `usb_f_*` gadget 模块），pacman 不可用，
载荷只能经串口传入（实测 1.6 MiB/s）。

## 12. Weston 闸门二：seat 交接失败根因与修复（2026-11-20 晚）

桌面载荷部署后，`mrr-gpu-check`（闸门一）已通过：渲染器 FD650，非 llvmpipe
（`logs/verify/gpu-after.txt`）。闸门二 `mrr-weston --gate 60` 首跑失败：

```
seat hand-off: this session is not on a seat; running the gate on tty2
error: the gate session produced no output
```

### 12.1 根因（journal 取证，不是猜测）

持久 journal（`/var/log/journal`）里上一次启动的记录显示：

```
[  649.318685] systemd[1]: Started Getty on tty2.
[ 1173.289646] systemd[1]: Stopping Getty on tty2...
```

`getty@tty2` 早在 649 s 就被一次更早的尝试拉起，但 logind 全程只有
session 1–4（ttyGS0 / manager / 两次 tty1），**tty2 从未产生登录会话**——
那个 agetty 带着旧配置停在登录提示符上。最终 `mrr-weston` 的
`systemctl start getty@tty2` 对已 active 的单元是**空操作**，不会触发新登录，
`/etc/profile.d/mrr-autostart.sh` 钩子永远没有机会消费 `/run/mrr-autostart.sh`。

同轮排查还确认了第二条独立事实：手动在 tty1 autologin 会话里跑同一闸门
（`logs/verify/gate2-hook.txt`）**通过**——`rc=124`、`GL renderer: FD650`、
`seat=seat0`、fault 0→0。即 GPU/DRM/Weston 路径本身没有问题，坏的只是交接。

### 12.2 修复（config/desktop/mrr-weston，三处）

1. `systemctl start` → **`systemctl restart`**：无论 getty 是否残留 active，
   都强制一次带最新 drop-in 的全新登录。
2. 等待条件从"交接文件非空"改为**子进程完成标记 `MRR_HANDOFF_RC=`**。
   原条件会在子进程刚打印 preflight 时就满足，父进程随即 `stop getty`
   （KillMode=control-group）把正在跑的 Weston 杀掉——这是修好 restart
   之后必然触发的第二个 bug。
3. 闸门结束后**删除 autologin drop-in 并 daemon-reload**，失败时打印
   `loginctl` 会话与 getty journal 尾部辅助诊断。root autologin 只作为
   闸门期间的一次性仪器，不留成永久登录策略。

### 12.3 修复后真机结果（60 秒闸门，正式通过）

推送修复版（SHA-256 经串口校验一致）后重跑 `mrr-weston --gate 60`
（`logs/verify/gate2-rerun-20261120.txt`）：

| 判据 | 实测 |
|---|---|
| seat 交接 | tty2 全新登录，钩子消费交接脚本 |
| Weston 存活 | `weston exit: 124`（60 s 到时仍存活） |
| 渲染器 | `GL renderer: FD650`（Freedreno 硬件） |
| GPU fault | 0 → 0（delta 0） |
| 闸门戳 | `/var/lib/mrr/weston-gate-ok` 已写入 |
| 清理 | `getty@tty2.service.d` 已删除，会话回到 tty1/ttyGS0 |

戳内 `connector=` 字段混入了日志杂行、`renderer=` 带时间戳前缀，属
sed 抽取对新日志格式的 cosmetic 问题，不影响 `mrr-desktop-mode` 的
`gate_ok` 判定（按 `FD650` 关键字匹配）。

### 12.4 30 分钟长跑（路线图 Phase 4 验收时长，已通过）

`mrr-weston --gate 1800` 于 2026-11-20 16:40–17:15（主机时间）在真机完成，
证据 `logs/verify/gate30-20261120.txt`：

| 判据 | 实测 |
|---|---|
| Weston 存活 | `weston exit: 124`（1800 s 到时仍存活） |
| 渲染器 | `GL renderer: FD650` |
| GPU fault | 0 → 0；跑后全量 dmesg 计数仍为 0 |
| 闸门戳 | `duration_s=1800`，`log=/var/log/mrr/weston-20261110T164519Z.log` |
| 触摸 | libinput 识别 `MRR-W29 GT7382 diagnostic touch`（本次启动为 event4），退出时干净移除 |
| 清理 | tty2 getty 停止、drop-in 删除，会话回到 tty1/ttyGS0 |

至此路线图第 4 节的 Weston 验收判据（FD650、无 llvmpipe、无 GPU fault、
连续 30–60 分钟）全部满足。"无 stale pixel" 一项在静态空画面下无从证伪，
动态窗口拖尾仍是已记录的内核/Mesa 层问题（`docs/gpu-trails-issue.md`），
留待 Phase 5 KWin 阶段与面板原生驱动一并处理。

长跑期间屏幕为刻意的近黑空画面（`#202020`、无面板无窗口），用户曾误以为
死机；串口探测（shell 仍被闸门占用 = 合成器存活）是区分两者的可靠手段。

## 13. 闸门三与 Plasma 首次真机启动（2026-11-20 晚）

30 分钟长跑通过后执行 `mrr-desktop-mode enable`：默认目标切到
`graphical.target`，`systemctl isolate graphical.target` 在线拉起 SDDM
（`logs/verify/desktop-enable-20261120.txt`）。

两个实际踩到的坑与处置：

1. **SDDM greeter 无屏幕键盘。** 镜像未装 `qtvirtualkeyboard`，触摸无法在
   登录屏输入密码。处置：按 bring-up 惯例配置 SDDM 自动登录
   （`/etc/sddm.conf.d/20-autologin.conf`，`User=mrr`、`Session=plasma.desktop`）。
   正式交付前要么补屏幕键盘，要么保留自动登录并明示。
   另注：本机 SDDM 的 greeter 实际用 `weston --shell=kiosk` 作显示服务器
   （不是注释里预期的 kwin_wayland），恰好落在已验证的 Weston 路径上。
2. **`/home/mrr` 属主是 root**，`sddm-helper` 报 `chdir( /home/mrr ) failed`
   后回退 greeter（exit 3）。`chown mrr:mrr /home/mrr && chmod 0700` 修复；
   `build-arch-rootfs.sh` 第 12 节已加属主断言，防止打包再次破坏。

修复后 Plasma 6 完整会话在真机运行（`logs/verify/fix-home-plasma-20261120.txt`、
`kwin-evidence-20261120.txt`、`kwin-renderer-20261120.txt`）：

| 判据 | 实测 |
|---|---|
| 登录 | SDDM autologin `Authentication for user "mrr" successful`，session 9 seat0/tty1 |
| 会话进程 | `startplasma-wayland`、`kwin_wayland`（自动选 DRM 后端）、`plasmashell`、`ksmserver`、`kded6`、`powerdevil`、PipeWire/WirePlumber 全部在跑 |
| KWin 合成 | `Compositing Type: OpenGL ES`，`OpenGL vendor: freedreno`，**`renderer: FD650`**，Mesa 26.2.7，EGL（qdbus6 supportInformation） |
| GPU fault | 0（dmesg 全量计数） |
| 内存 | 7564 MiB 总量，会话起来后 used ≈ 2267 MiB |
| 触摸设备 | `MRR-W29 GT7382 diagnostic touch` 在 event4 |

待用户实机确认：桌面可见性、触摸点击/拖动、窗口拖尾（已知 simpledrm/KMSRO
跨设备路径问题，`docs/gpu-trails-issue.md`）。journal 中的 portal 注册
warning 与 slpi remoteproc 崩溃（传感器 DSP 固件缺失）均与显示路径无关。

## 14. 首次长时间放置暴露的三个问题与修复（2026-11-20 夜）

Plasma 起来后放置约 4.5 小时，用户回来看到黑屏、USB 串口消失。唤醒后逐项
定位（`logs/verify/lag-diag-20261120.txt`、`lag-fix-20261120.txt`）：

### 14.1 黑屏 + USB 消失 = 系统休眠，不是显示故障

journal 有完整的 `System Suspend` / `Reached target Suspend` / resume 记录。
Powerdevil 默认电源策略在空闲后把整机挂起，gadget 串口随之消失，只能物理
按电源键唤醒。GPU 本身无恙：唤醒后 KWin 仍是 `OpenGL ES / freedreno /
FD650`，fault 0。

修复（已真机生效并固化进构建）：
- `systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target`
- `~mrr/.config/powermanagementprofilesrc`：AC/Battery/LowBattery 三档
  DPMS 与 SuspendSession 全部 `idleTime=0`
- 构建脚本 desktop 阶段安装同名配置并 mask（`config/desktop/powermanagementprofilesrc-mrr`）

### 14.2 卡顿 = powersave 调频残留，不是调度器 bug

三个 cpufreq policy 全部 `powersave`，银核簇钉在 **300 MHz**（上限
1804800）。这是早期 bring-up 测试恢复 powersave 的遗留。改 `schedutil`
后银核立即升到 1171 MHz，load 从 1.4 降到 0.46。固化方式：
`/etc/tmpfiles.d/mrr-cpufreq.conf`（`config/desktop/mrr-cpufreq.tmpfiles`），
每次开机由 systemd-tmpfiles 写入，覆盖 initramfs 的遗留设置。

### 14.3 屏幕键盘不弹 = 配置问题，包其实已装

`qt6-virtualkeyboard 6.12.0-1` 与 `plasma-keyboard` **都已在镜像里**，
`libqtvirtualkeyboardplugin.so` 也在。不弹的原因有二：
1. `mrr-wayland.sh` 把 `QT_IM_MODULE` 默认成 `fcitx`，而 fcitx5 并未自启，
   Qt 应用（含锁屏）因此没有任何可用输入法；
2. KWin 未配置 `InputMethod`，plasma-keyboard 从未被拉起。

修复：`~mrr/.config/kwinrc` 写
`[Wayland] InputMethod=/usr/share/applications/org.kde.plasma.keyboard.desktop`、
`VirtualKeyboardEnabled=true`；`QT_IM_MODULE` 默认改 `qtvirtualkeyboard`。
两处均已同步进 `config/desktop/`（`kwinrc-mrr`、`profile-mrr-wayland.sh`）。

注意：`systemctl --user restart plasma-kwin_wayland` 会结束整个 Plasma
会话回到 SDDM greeter（ksmserver 视合成器重启为会话退出）；应用配置的正确
姿势是改完配置后 `systemctl restart sddm` 触发自动登录进新会话。

### 14.4 其他待办

- **wlan0 缺失**：Arch 启动里 `nmcli device status` 只有 lo。QCA6390 的
  ath11k 板级固件（board-2.bin）尚未随 Arch 路径加载，WiFi/pacman 联网
  不可用；需要按 Alpine 路径的固件暂存方式补齐（Phase 8）。
- 锁屏密码为 `mrr`（root 同）。自动锁屏已在 bring-up 配置中关闭，
  待 OSK 全路径验证后再评估恢复。

---

## 15. QCA6390 / ath11k 无线打通（arch-v5 / arch-v6）

### 15.1 以前"DTB 无 pcie 节点"的结论是错的

运行内核的 `/proc/device-tree` 在本机上**不展开**（节点为空并不代表 DTB 里
没有节点）。真正的检查方式应当直接读 `/sys/firmware/fdt`：

```
strings /sys/firmware/fdt | grep pcie          # pcie@1c00000 / wifi@0 都在
cat /proc/device-tree/soc@0/pcie@1c00000/status
```

结论：radios DTB 里 `pcie@1c00000`、`phy@1c06000`、`wifi@0`
（`pci17cb,1101`，`qcom,calibration-variant = "Huawei_MRR-W29"`）均已 `okay`。

### 15.2 真正生效的不是 ESP，而是 fastboot 刷进去的 recovery 载荷

启动链实际由 recovery 分区里的镜像决定（前 32 MiB 是 stock `ANDROID!` 头 +
UEFI/ESP 段，32 MiB 偏移处是 FIT：kernel + ramdisk + fdt）。因此
`/data` 上的 `arch-boot.cfg` 门控、ESP 里的 `linux/mrr-w29.dtb` 都不是权威；
改 DTB 必须重打 FIT 并刷 recovery。

- `scripts/package-arch-flash.sh` 正是做这件事：内核/ramdisk 复用，
  只有 FIT 中的 fdt 换掉，前 32 MiB 逐字节校验不变。
- arch-v5 = arch-v4 + `...-gravity-v10-radios.dtb`（134951 B，
  `ad361735809067cf...`）。刷入后 `1c00000.pcie` 平台设备出现，
  `qcom-pcie` 进入 probe（`supply vdda not found, using dummy regulator`）。

### 15.3 PHY 是模块，必须加载后才真正 link up

`CONFIG_PHY_QCOM_QMP_PCIE=m`。加载 `/usr/lib/mrr-modules/stable-v2/` 闭包后：

```
qcom-pcie 1c00000.pcie: PCIe Gen.2 x1 link up
pci 0000:00:00.0: [17cb:010b] PCIe Root Port
pci 0000:01:00.0: [17cb:1101] PCIe Endpoint
ath11k_pci 0000:01:00.0: qca6390 hw2.0
ath11k_pci 0000:01:00.0: fw_version 0x10121492 fw_build_timestamp 2021-11-04
ath11k_pci 0000:01:00.0 wlp1s0: renamed from wlan0
```

`nmcli dev wifi rescan` 可扫到周边热点，射频工作正常。
`systemctl enable mrr-radio-audio.service` 已生效（开机自动加载闭包）。

### 15.4 arch-v6：让 Arch 成为默认系统

Gate 文件写在 Huawei userdata 的 F2FS 上，**从诊断 shell 写入不能持久**：
模块已加载时 `rmmod` 返回 EBUSY，普通 `mount -t mrr_f2fs_userdata` 卸载时
不会置 `CP_UMOUNT_FLAG`，下次启动回放旧 checkpoint，门控回退。

arch-v6 的做法是让 `mrr-start-arch` 不再读门控（
`scripts/patch-initramfs-arch-primary.sh` 打补丁后重打 FIT）：
每次启动都尝试 Arch 交接，预检失败仍落回诊断 shell，不会死循环。
刷入 arch-v6 后串口直接出现 `mrr-w29 login:`，Plasma（plasmashell +
kwin_wayland）正常起来。

### 15.5 音频仍未通（当前明确错误）

声卡 0 `H2021M` 与 `pcmC0D0p` 存在，但 `snd_pcm_prepare` 返回 -22：

```
qcom-q6afe aprsvc:service:4:4: cmd = 0x100ef returned error = 0x2
AFE enable for port 0x9000 failed -22
q6afe-dai ...: fail to start AFE port 18
ASoC error (-22): at snd_soc_dai_prepare() on PRIMARY_TDM_RX_0
```

即 DSP 侧明确拒绝 AFE port 0x9000 的 enable（TDM 端口参数不被 DSP 接受），
与 SmartPA 驱动名冲突（内置 `aw882xx_smartpa` 占用 i2c 3-0030..33）是两件事：
解绑那 4 个 i2c 设备会让整张声卡消失（内置 vendor 驱动就是卡的 codec 组件）。
下一步应从 `snd-soc-mrr-kona` 的 TDM 端口参数与 ADSP 镜像版本一致性入手。
