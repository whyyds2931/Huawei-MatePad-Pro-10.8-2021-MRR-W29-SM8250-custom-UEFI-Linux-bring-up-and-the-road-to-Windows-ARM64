# Arch Linux ARM 第一阶段实施记录（Phase 0–3）

日期：2026-11-19（Asia/Shanghai）
对应路线图：`docs/linux-architecture-audit-and-roadmap.md` 第 9 节 Phase 0–3

## 1. 结论

本次交付把路线图中的 **Phase 0（基线冻结）、Phase 1（最小 Arch ARM 根文件系统）、
Phase 2（独立 Arch 镜像与安装路径）、Phase 3（手动扩容工具）** 全部落到了可执行的
脚本与可校验的产物上。Alpine/Xfce 桌面路径、`desktop.img`、UEFI/ESP 打包流程均未修改。

仍然是**离线交付**：所有结论都来自宿主机的构建与离线校验，真机尚未刷入。真机验收项在
第 8 节单独列出，未通过的项目不计入"已验证"。

三条关键设计决定：

| 决定 | 原因 |
|---|---|
| Arch 使用独立镜像 `arch-root.img`，与 `desktop.img` 并列 | 保留已验证的 Alpine/Xfce 回退，符合路线图"不覆盖 desktop.img" |
| 启动由 `arch-boot.cfg` 门控，默认关闭 | 镜像损坏时不需要重新刷机就能回到诊断 shell/桌面 |
| Arch 分支插在 `/init` 的桌面子 shell **之前** | 原 `/init` 会先挂载 userdata 并启动 Xfce，与 Arch 争用同一份 userdata |

## 2. 产物清单

### 2.1 可刷入/可安装的产物

| 文件 | 说明 |
|---|---|
| `out/arch-v1/arch-base-rootfs.tar.gz` | 最小 Arch ARM aarch64 根文件系统（systemd 262.2、sshd、NetworkManager、PipeWire、Mesa），265 个包 / 2.8 GiB |
| `out/arch-v1/arch-root.img.gz` | 16 GiB 稀疏 ext4 的压缩包（1.08 GiB），卷标 `ARCHROOT`，UUID `2c7d9e14-…`，占用 759502 / 4194304 块（约 2.9 GiB） |
| `out/arch-v1/arch-root.img.sha256` | 未压缩镜像的 SHA-256 `a6e0e78a…`，设备侧安装脚本据此校验 |
| `out/arch-v1/arch-root.img.verify.txt` | 离线校验报告（superblock / e2fsck / 关键路径 / 首启动状态 / 内核残留） |
| `out/arch-v1/initramfs-arch-v1.img` | 在 stable-v2 基线 initramfs 上**追加** Arch 分支后的新 initramfs（977 → 984 条目） |
| `out/arch-v1/phase0-baseline.sha256` | Phase 0 基线冻结清单 |

未压缩的 `arch-root.img` 只留在构建目录（`$ARCH_WORK/artifacts/`）：16 GiB 稀疏文件
复制到 NTFS 会退化成 16 GiB 实际占用，而设备侧本来就用 `.gz`。

镜像内已包含 `qcom/a650_sqe.fw`、`qcom/a650_gmu.bin`（Adreno 650）与
`ath11k/QCA6390/hw2.0/{amss,board-2,m3}.bin`（Wi-Fi），Phase 4 的设备侧重探不需要
再从 initramfs 里找固件。镜像内**只有** `7.2.0+` 一个模块树，`/boot` 为空。

### 2.2 脚本

| 脚本 | 运行位置 | 作用 |
|---|---|---|
| `scripts/build-arch-rootfs.sh` | 宿主 Linux/WSL（非 root） | 构建 rootfs：解包、系统升级、装包、配置、打包 |
| `scripts/build-arch-image.sh` | 宿主（非 root） | `mke2fs -d` 直接生成稀疏 ext4，无需 loop/mount |
| `scripts/verify-arch-image.sh` | 宿主（非 root） | 离线校验镜像：superblock、`e2fsck -fn`、关键路径、首启动状态、内核残留 |
| `scripts/verify-arch-units.sh` | 宿主（非 root） | 用镜像自带的 `systemd-analyze` 校验单元与依赖 |
| `scripts/build-arch-initramfs.sh` | 宿主（非 root） | 把 Arch 分支注入现有 initramfs，原 `/init` 正文不改 |
| `scripts/resize-linux-image.sh` | 宿主（非 root） | 手动扩容：预检 → truncate → `e2fsck -f` → `resize2fs` → 核验 |
| `scripts/test-resize-linux-image.sh` | 宿主（非 root） | 在镜像副本上跑 6 个扩容用例 |
| `scripts/phase0-baseline-manifest.sh` | 宿主 | 记录基线产物的 SHA-256 与回退路径 |
| `scripts/mount-arch-image.sh` | initramfs | 严格预检后挂载 userdata + ext4，失败不留残余 |
| `scripts/switch-to-arch.sh` | initramfs（PID 1） | 移动 `/dev /proc /sys` 后 `switch_root` 进 systemd |
| `scripts/start-arch.sh` | initramfs | 门控 + 挂载 + 试运行校验 + 清理后台任务 |
| `scripts/unmount-arch-image.sh` | initramfs | 干净卸载 ext4/loop/F2FS |
| `scripts/arch-boot-toggle.sh` | initramfs shell | `mrr-arch-boot status\|enable\|disable` |
| `scripts/install-arch-image.sh` | initramfs shell | 把镜像安全安装进 userdata |

### 2.3 配置

`config/arch-image.conf` 集中了镜像目录名、卷标、UUID、容量上下限、扩容步长、
userdata 保留量、门控文件名。initramfs 侧脚本内只保留与该文件一致的兜底默认值
（initramfs 里读不到仓库），实际值一律以注入的 `/etc/arch-image.conf` 为准。

## 3. 启动链变更

变更前后的路径：

```text
变更前（保留，未改动）
UEFI → initramfs /init → [后台] mrr-start-persistent → 挂载 desktop.img → OpenRC → Xfce

变更后（新增分支）
UEFI → initramfs /init
        ├─ 触摸/传感器/诊断循环启动（不变）
        ├─ 新增：if mrr-start-arch; then exec mrr-switch-to-arch; fi
        │        ├─ 加载 rtc/背光模块
        │        ├─ 挂载 userdata → arch-root.img → ext4
        │        ├─ 校验 arch-boot.cfg 门控
        │        ├─ dry-run 校验（ELF/systemd/os-release/挂载点）
        │        ├─ 终止 initramfs 后台任务
        │        └─ 移动 /dev /proc /sys → switch_root → systemd
        └─ 门控关闭或任一步失败 → 原样继续 → 桌面子 shell（原有逻辑）
```

`switch-to-arch.sh` 在动第一个挂载之前完成全部检查，因此失败路径不会破坏
诊断 shell；`start-arch.sh` 失败时会调用 `mrr-unmount-arch` 把 loop、ext4、
F2FS 全部退回只读状态。

### 3.1 为什么必须插在桌面子 shell 之前

原 `/init` 中有一段后台子 shell：

```sh
(
  insmod overlay/quota/rtc
  mrr-start-backlight &
  /bin/mrr-start-persistent        # 挂载 userdata + desktop.img，启动 Xfce
) > /run/desktop-start.log 2>&1 &
```

如果 Arch 分支放在它之后，userdata 已被 `desktop.img` 占用，Arch 的挂载会互相
冲突，而且 Xorg/Xfce 会和 systemd 同时运行。因此 hook 插在 `(` 之前，并由
`mrr-start-arch` 自己补做背光/RTC 模块加载。

### 3.2 switch_root 的三个细节

1. **先移走根挂载**：`/run` 里放着 ext4 挂载点，直接 `umount /run` 会连带惰性卸载
   根文件系统。脚本先把挂载点 `mount --move` 到 `/archroot`，再释放 `/run`。
2. **debugfs 先于 /sys 迁移**：`/sys/kernel/debug` 是 `/sys` 的子挂载，不先移走会让
   `mount --move /sys` 返回 EBUSY。移不动的挂载一律惰性卸载，交给 systemd 重建。
3. **PID 1 身份**：`switch_root` 必须由 PID 1 执行，否则 systemd 会变成 PID 2。
   因此分成"子进程做检查"和"PID 1 做切换"两个脚本。

## 4. 根文件系统设计

| 项目 | 取值 | 理由 |
|---|---|---|
| init | systemd 262 | 目标架构要求 |
| 默认 target | `multi-user.target` | Phase 1 只验收 systemd/串口/SSH/存储，不提前拉起图形 |
| 串口登录 | `70-mrr-console.rules` → `serial-getty@ttyGS0` | `ttyGS0` 在 UDC 绑定后才出现，只能靠 udev 触发 |
| 控制台登录 | `getty@tty1` | 屏幕键盘/外接键盘可用 |
| 日志 | journald `Storage=persistent`，上限 128 MiB | 重启后仍能取回上一次启动日志，这是唯一的死后取证通道 |
| 时间 | `systemd-timesyncd` + `rtc-pm8xxx` | RTC 未标定，联网后校时 |
| 网络 | NetworkManager（`dns=default`） | 不引入 systemd-resolved，减少一层依赖 |
| SSH | `PermitRootLogin prohibit-password`，普通用户可密码登录 | 首启即可进系统；root 仅密钥 |
| 用户 | `mrr`（uid 1000），`wheel,video,render,input,audio,network,storage,power,lp` | 后续 Plasma/PipeWire/输入设备需要 |
| 声卡 | PipeWire + WirePlumber，用户级 socket 已启用 | Phase 8 的用户空间已就位 |
| GPU | `mesa` + `libdrm` | Freedreno/FD650 由 Mesa 直接支持 |
| 内核模块 | `7.2.0+` 树下放 `mrr_gt7382`、`f2fs_mrr_userdata`、`rtc-pm8xxx`、`aw882xx` | 设备侧可 `modprobe`，与 initramfs 中已加载的模块同源 |
| fstab | 只有 `/tmp` 一行 tmpfs | 根由 initramfs 提供，写 root 条目会让 systemd 二次挂载 |
| 屏蔽单元 | `systemd-oomd`（缺 `CONFIG_PSI`）、`systemd-firstboot` | 避免每次启动都产生失败单元 |

镜像标记 `/etc/mrr-arch-image` 内容为 `MRR_ARCH_IMAGE_V1`，挂载脚本据此确认
挂到的是本项目构建的镜像，而不是别的 ext4。

## 5. 非 root 构建方法

宿主机没有 root 密码，因此整个构建不依赖 sudo：

```text
unshare -r --map-root-user --mount --pid --fork   → 用户命名空间内成为 "root"
qemu-aarch64-static + binfmt_misc(F)              → 直接执行 aarch64 二进制
tar --no-same-owner                               → 文件全部归 root（镜像正确属主）
mke2fs -d <tree>                                  → 无需 loop/mount 填充 ext4
```

这套组合使 `pacman`、`systemctl enable`、`depmod`、`locale-gen` 都能在 x86 主机上
真实运行，而不是"手工拼文件"。

### 5.1 过程中遇到并修复的阻塞

| 现象 | 根因 | 处理 |
|---|---|---|
| `tar: Cannot open ... Permission denied` | 官方 tarball 含 0555 只读目录，普通用户无法写入 | 在用户命名空间内以 root 身份解包（拥有 `CAP_DAC_OVERRIDE`） |
| `failed to chown temporary download directory` | pacman 7 默认用 `alpm` 用户做下载沙箱，该 uid 未映射 | 构建期注释 `DownloadUser` 并设 `DisableSandbox` |
| `could not determine cachedir mount point` | `CheckSpace` 的 `statvfs()` 在用户命名空间内失败 | 构建期关闭 `CheckSpace`，镜像内保持开启 |
| `unable to lock database` | 上一次被中断的 pacman 留下 `db.lck` | 构建前清理锁文件 |
| `signature ... unknown trust` | tarball 的 keyring 早于镜像 | `pacman-key --populate archlinuxarm`；仍失败则仅构建期 `SigLevel = Never`，打包前恢复 |
| `openssl` 破坏 `libcrypto.so=3-64` 依赖 | tarball 滞后于镜像，局部安装会跨大版本 | 先做完整系统升级再装包 |
| 内核包下载极慢（且随后即删） | 升级会拉 `linux-aarch64` | 升级**前**先 `-Rdd` 移除发行版内核 |
| 移除的发行版内核又被升级装回，`/boot` 多出 51 MiB Image、`/usr/lib/modules` 多出 208 MiB | `--nohooks` 在 pacman 7.1 中不存在，命令静默失败，`\|\| true` 吞掉了错误 | 去掉该参数；`IgnorePkg = linux-aarch64`；升级后再移除一次并断言 `pacman -Q` 失败 |
| 镜像逻辑大小变成 128 GiB | `mke2fs` 末尾参数是**块数**（按 `-b` 块大小），不是字节数也不是扇区数 | 按 `SIZE/4096` 计算块数，并在 mkfs 后用 `dumpe2fs` + `stat` 断言三方一致 |

镜像内 `pacman.conf` 的 `DownloadUser`/`CheckSpace`/`SigLevel` 在打包前都已恢复为
发行版默认值，构建期的放宽不会带到设备上。

## 6. 离线验收

判定标准与实际结果：

| 项目 | 方法 | 结果 |
|---|---|---|
| ext4 结构完整 | `e2fsck -fn` | PASS（4194304 块，759502 已用） |
| 镜像尺寸一致 | `dumpe2fs` 块数 × 块大小 == `stat` 文件大小 == 配置值 | PASS（16 GiB 三方一致） |
| 关键路径存在 | `debugfs stat` 逐项检查 18 个路径 | PASS |
| 服务已启用 | `multi-user.target.wants` 下的 sshd / NetworkManager / fstrim 符号链接 | PASS |
| 单元与依赖 | 镜像自带 `systemd-analyze verify`（9 个单元） | PASS |
| 首启动状态正确 | `machine-id` 为空、无 SSH 主机密钥 | PASS |
| 不重复挂载根 | `fstab` 无 `/` 条目 | PASS |
| 无外来内核 | `/boot` 为空、`/usr/lib/modules` 只有 `7.2.0+` | PASS |
| 镜像体积可控 | 逻辑 16 GiB / 实际占用 2.5 GiB（宿主 ext4） | PASS |
| initramfs 脚本语法 | 用 initramfs 自带 busybox ash `sh -n`（6 个脚本 + `/init`） | PASS |
| initramfs 只增不改 | 977 → 984 条目，`/init` 原正文未变，钩子位置在桌面子 shell 之前 | PASS |
| 扩容 6 个用例 | `scripts/test-resize-linux-image.sh` | PASS（13/13 断言） |

`systemd-analyze` 是在 qemu-user 下跑的，`Failed to acquire PID reference` 与
`Command ... is not executable` 属于 qemu 假阴性，已在脚本里过滤；剩下的告警才是真问题
（当前没有）。

## 7. 设备侧部署（真机，需要授权后执行）

前提：设备已能进入现有 Linux 诊断 shell（USB 串口 `ttyGS0`）。

```sh
# 1) 主机把镜像推到设备 RAM（gzip 后 1.08 GiB）
#    与现有 desktop 安装流程一致：serial-push / adb push 到 /run
#    payload 路径固定为 /run/mrr-arch.img.gz

# 2) 设备侧安装（不会碰 desktop.img；已存在则需显式 MRR_ARCH_REPLACE=1）
mrr-install-arch a6e0e78a1f0f4b61357084a3684d7cc53a07a329a4caeefd067f6a4f0ba1a8a8

# 3) 打开门控
mrr-arch-boot enable

# 4) 重启（reboot 会回到 HarmonyOS，需重新写入 Linux payload，见 README）
```

回到 Alpine/Xfce：`mrr-arch-boot disable`，或从串口 shell 删除
`/data/mrr-linux/arch-boot.cfg`。

**注意**：`initramfs-arch-v1.img` 里同时注入了 `mrr-install-arch` 和 `mrr-arch-boot`，
所以安装与回退都不需要主机工具；但这两个命令只在新 initramfs 启动后才存在，
必须先把 `initramfs-arch-v1.img` 打包进 ESP 并启动一次。

## 8. 尚未验证（必须在真机上完成）

| 项目 | 风险 |
|---|---|
| systemd 真的成为 PID 1 | 离线只能验证二进制/单元，无法验证 `switch_root` 后的运行期 |
| `switch_root` 后 `/dev /proc /sys` 可用 | 依赖 busybox `switch_root` 与挂载迁移，真机需看 `systemctl status` |
| 串口 getty 与 systemd 的竞争 | udev 规则路径未在真机跑过 |
| GPU：Mesa/Freedreno 在 Wayland 下 | 路线图要求先 Weston 再 KWin，本轮未涉及 |
| 触控在 libinput 下 | 诊断模块产出的 evdev 设备名需被 libinput 接受 |
| 历史 cmdline `root=PARTLABEL=archroot rootfstype=f2fs` | 见第 9 节，可能让 `-.mount` 生成失败 |

## 9. 关于内核命令行的遗留参数

当前真机 cmdline 含：

```text
root=PARTLABEL=archroot rw rootwait rootfstype=f2fs
```

`root=` 指向一个不存在的分区标签，`rootfstype=f2fs` 与实际 ext4 不符。
`systemd-fstab-generator` 会据此生成 `-.mount`，可能在启动时报错并拖慢甚至中断
`local-fs.target`。

本轮的取舍是：**不改 cmdline**（路线图明确要求不能贸然修改），
而是让 Arch 分支在门控与校验之后切换，并把该风险记录在案。若真机出现
`-.mount` 相关失败，两条可选修法：

1. 在 SimpleInit 里新增一个独立启动项，cmdline 去掉 `root=`/`rootfstype=`/`rootwait`，
   保留 `console= earlycon= loglevel= ...`；原启动项不动，随时可回退。
2. 保留旧 cmdline，附加 `systemd.mask=-.mount`，阻止生成该挂载单元。

两种做法都需要重打包 ESP，属于下一次刷写动作，本轮不执行。

## 10. 校验与记录

| 文件 | 内容 |
|---|---|
| `out/arch-v1/arch-root.img.verify.txt` | `verify-arch-image.sh` 的完整报告（30 项断言，0 项失败，RESULT: PASS） |
| `out/arch-v1/arch-root.img.manifest.txt` | 逻辑/实际容量、UUID、卷标、块数、inode 数、fsck 结论 |
| `out/arch-v1/arch-root.img.fsck.txt` | `e2fsck -fn` 原始输出 |
| `out/arch-v1/arch-base-packages.txt` | 265 个已安装包与版本 |
| `out/arch-v1/arch-base-manifest.txt` | rootfs 文件数、包数、体积、marker |
| `out/arch-v1/resize-selftest.txt` | 扩容 6 个用例、13 条断言 |
| `out/arch-v1/phase0-baseline.sha256` | Phase 0 基线哈希与回退路径 |
| `out/arch-v1/*.sha256` | 各交付产物的传输校验值 |

复现全部构建与校验（宿主需 WSL/Linux，非 root）：

```bash
scripts/phase0-baseline-manifest.sh          # Phase 0
scripts/build-arch-rootfs.sh base            # Phase 1
scripts/build-arch-image.sh                  # Phase 2（含 e2fsck 与尺寸断言）
scripts/verify-arch-image.sh                 # 离线校验
scripts/verify-arch-units.sh                 # systemd 单元校验
scripts/build-arch-initramfs.sh              # 启动分支注入
scripts/test-resize-linux-image.sh           # Phase 3 自测
```

桌面阶段（Phase 4–6 的载荷）目前只是准备好、未构建：

```bash
scripts/build-arch-rootfs.sh desktop   # 追加 weston/plasma-meta/sddm/noto-cjk/fcitx5
```

这一步已验证包名全部存在于 ALARM 镜像（`plasma-meta 6.8-1`、`weston 15.0.1-3`、
`noto-fonts-cjk`、`fcitx5` 等），但下载量约 1.5 GiB、安装与打包耗时明显更长，
且在上 Weston 之前无法验证，本轮按路线图"先 Weston 再 Plasma"的顺序没有构建。
