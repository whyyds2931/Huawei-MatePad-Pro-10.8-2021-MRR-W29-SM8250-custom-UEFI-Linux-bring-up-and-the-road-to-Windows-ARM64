# 恢复流程（2026-11-26 修订 v2：启动链在 recovery 的 FIT 里）

> 本文替换上一版。上一版让用户"刷 patch/ESP 里的 initramfs"，**这是错的**，原因见第 0 节。
> 所有结论都有实测证据，未验证的地方单独标注。

---

## 0. 上一版错在哪

上一版的判断是：U-Boot → SimpleInit（EFI）→ `patch` 分区里的 `/linux/Image` + `/linux/initrd.img`。
**实测推翻**，三条硬证据：

| 证据 | 内容 |
|---|---|
| FIT 配置名 | `out/mic4-smp2p13/fit-mic4-smp2p13.its` 里 `configurations { default = "conf-1"; }`；设备 `/proc/device-tree/chosen/u-boot,bootconf` 正好是 **`conf-1`** |
| initrd 字节数 | 设备 `linux,initrd-end − linux,initrd-start` = **23,898,793**；`out/mic4-smp2p13/initramfs-mic4-loopfix.img` 字节数 **完全相等** |
| FIT 魔数位置 | `/dev/sda19`（recovery）偏移 **33,554,432**（32 MiB）处是 `d0 0d fe ed`；本地 `recovery-mic4-smp2p13.img` 同一偏移、同魔数、总长 40,808,292 |

**结论：recovery 分区（sda19，96 MiB）= `[0, 32MiB)` 的 Android boot 头与填充 + `[32MiB, 96MiB)` 的 FIT 镜像**，
FIT 内含 `kernel.gz` + `ramdisk` + `dtb`，U-Boot 按 `conf-1` 启动它。
`patch`(sda30) 里的 `LINUX/Image`(11-12 构建) 和 `INITRD.IMG`(14.7 MB，挂 desktop.img) 都**不是**当前启动路径。

> 设备前 32 MiB 与本地镜像 sha256 完全一致（`f0dc022e…`）；32 MiB 之后差 4 字节（FIT totalsize 40,808,288 vs 40,808,292），
> 属同一条链的相邻构建。**以 `C:\mrr-backup\partitions\recovery.img.gz` 为准**（那是设备上的实物）。

---

## 1. userdata 里到底有什么（已实测挂载确认）

用 `mount -t mrr_f2fs_userdata -o rw /dev/sda41` 以读写别名挂载成功（同一 superblock，安全），实测：

```
/mnt/ud3/                      drwxrwx--x  alarm:alarm   105G，已用 22G（HarmonyOS /data 全套）
/mnt/ud3/mrr-linux/            drwx------  root:root     只有两个条目
/mnt/ud3/mrr-linux/arch-boot.cfg    0644 root:root         129 B
/mnt/ud3/mrr-linux/arch-root.img    0600 root:root   17,179,869,184 B（blocks 33,245,184，非稀疏）
```

- `arch-boot.cfg` 当前内容：`ARCH_BOOT=disabled / ARCH_BOOT_ONESHOT=1 / disarmed_at=…`。
  **arch-v6 起启动门控已废弃**（`mrr-start-arch` 里写死 "gate ignored in arch-v6"），这个文件留着无害、不给也行。
- **userdata 里没有内核、没有 initramfs**；启动链只在 recovery 分区。
- userdata 其余 22 GB 是 HarmonyOS 应用数据，格式化会一并消失，本备份不覆盖它（也不需要）。

---

## 2. 注入后必须过的校验（真正的"恢复契约"）

来自 recovery 里 initramfs 的 `/bin/mrr-mount-arch` 与 `/bin/mrr-switch-to-arch`，逐条实测核对：

| # | 校验项 | 要求值 | 我们的备份 |
|---|---|---|---|
| 1 | userdata 分区起始扇区 | `26062848` | GPT 头已备份 |
| 2 | userdata 扇区数 | `219480064`（= 112,373,792,768 B） | 同上 |
| 3 | `PARTNAME` | `userdata` | — |
| 4 | userdata f2fs **UUID** | `f9cc368c-cfb2-41df-8948-cd34b2e739da` | 见第 5 节 |
| 5 | userdata 挂载 | 必须用 `mrr_f2fs_userdata` **RW** 挂上（Arch 路径禁止 RO 回退） | 模块在 initramfs 里 |
| 6 | `mrr-linux` 目录 | 存在、非符号链接 | 需重建 |
| 7 | `mrr-linux/arch-root.img` | 普通文件，8 GiB ≤ size ≤ 48 GiB | 17,179,869,184 ✅ |
| 8 | 镜像 ext4 UUID | `2c7d9e14-8b6a-4f3d-9a51-0e5c7b1d3f60` | ✅ 已从 seg00 超级块读出 |
| 9 | 镜像 ext4 卷标 | `ARCHROOT` | ✅ |
| 10 | 镜像内 `/etc/mrr-arch-image` 首行 | `MRR_ARCH_IMAGE_V1` | ✅（设备侧 `cat` 确认） |
| 11 | ext4 可 RW 挂载 | 干净、无需修复 | e2fsck 后 5 pass 全清 |

第 8/9/10 条是**从备份文件本身**读出来的，不是抄文档：
超级块 `blocks_count=4194304 × 4096 = 17,179,869,184`，`state=3`（clean），`inode_count=1048576`。

---

## 3. 备份里的哪一块对应恢复的哪一步

| 恢复动作 | 用哪个产物 |
|---|---|
| 启动链（内核 + initramfs + dtb） | `recovery` ← `out/fit-rekey/auto/recovery-auto.img` |
| 关闭 AVB（**必须与上一条成对**） | `vbmeta` + `recovery_vbmeta` ← `avb/*.img`（**Flags=3**） |
| **启动配置盘（simpleinit 配置）** | `reserved1` ← `partitions/reserved1.img.gz`（8 MiB，FAT16 卷标 `MRR_CFG`） |
| **simpleinit 的 ESP** | `patch` ← `partitions/patch.img.gz`（256 MiB，FAT32） |
| dtbo overlay | `dtbo` ← `partitions/dtbo.img.gz`（24 MiB，32 个 overlay） |
| Android BCB（进 recovery） | `misc` ← 前 32 B 写 `boot-recovery`，补齐 2 MiB |
| 分区表（若被魔改包改动） | `partitions/gpt-sda-head.bin`（GPT 主头，17,408 B） |
| Arch 根文件系统 | `rootfs/seg00..15.gz`（7.7 GB，展开 16 GiB） |
| 其余原厂分区 | `partitions/*.img.gz`（23 个，123 MB） |

### 3.1 「恢复出厂设置」会重置的**非数据**分区（2026-11-27 踩坑记录）

恢复出厂**不只清 userdata**。实测被重置、且直接决定 Linux 能不能起来的有四个：

| 分区 | 内容 | 重置后果 |
|---|---|---|
| `reserved1` | FAT16 `MRR_CFG`，simpleinit 的配置（`boot.default` / `extra.cmdline` / `skip_kernel_fdt_cmdline`） | 内核拿不到完整 cmdline |
| `patch` | FAT32，simpleinit 的 ESP + 日志 | 启动链上层配置丢失 |
| `dtbo` | 32 个 overlay，U-Boot 叠到 FIT 的 DTB 上 | SMMU/驱动映射错乱 |
| `vbmeta` / `recovery_vbmeta` | 原厂签名（`Flags=2`，带 hashtree 描述符） | 重打的 recovery 过不了校验 → **黑屏** |

**三条硬结论：**

1. **`vbmeta` 不能单独刷回原版。** 重打的 recovery（hash 变了）+ 原版 vbmeta（`Flags=2`，仍校验 hash）= 直接黑屏，连内核都不跑。正确组合恒为 `Flags=3`（`VERIFICATION_DISABLED|HASHTREE_DISABLED`）+ 新 recovery。
2. **判断“内核卡在哪”只看一行**：屏幕/串口出现 `MRR-W29 Linux bring-up initramfs`（`/init` 第 11 行）才算进了用户空间。**没有这行 = 内核没起来**，此时“没有 COM 口”是结果不是原因——`ttyGS0` 由内核内置 `g_serial` + UDC 绑定产生，不是 initramfs 脚本配的，改 USB 配置也没用。
3. **`androidboot.usbcontroller=a600000.dwc3` 只对 Android init 有意义**，内核不解析 `androidboot.*`。recovery 头部 cmdline（424 B）里**没有独立的 `console=`**，屏幕能看到内核日志是靠 fbcon 兜底；显式加 `console=tty0` 才能保证输出落在屏幕上。

---

## 4. 三步恢复

### 第 1 步：刷回启动链

```bash
fastboot flash recovery_vbmeta recovery_vbmeta.img     # 已解锁，先刷这个
fastboot flash recovery        recovery.img            # 解压 partitions/recovery.img.gz
```

> 只刷 `recovery` 是不够的：`recovery.img` 里的 FIT 带 `kernel.gz`，内核与 initramfs 是配套的。
> 不要试图只换 initramfs —— FIT 有 hash 校验，改一个字节就得重打整包。

刷完 `fastboot reboot`，设备会进 recovery 里的 initramfs：
先试 Arch（失败）→ 落到**诊断 shell**，串口 `ttyGS0` 自动起 getty，**这就是恢复环境**，不需要另外做镜像。

### 第 2 步：注入镜像（不是整盘 dd）

进串口 shell 后：

```sh
# 只挂 f2fs 容器，不碰镜像（脚本自带的维护模式）
MRR_ARCH_USERDATA_ONLY=1 /bin/mrr-mount-arch
# 输出 MRR_ARCH_USERDATA_MOUNTED，挂载点 /run/android-data-rw

mkdir -p /run/android-data-rw/mrr-linux
# 起 NCM 网卡（Windows 免驱，实测 44–61 MB/s）后收流：
nc -l -p 5555 > /run/android-data-rw/mrr-linux/arch-root.img
```

PC 侧用 `scripts/restore-push.py` 流式推送（16 段 gzip 顺序解压发送，PC 上不落 16 GiB 临时文件）。
传完两端各自算 sha256 比对：PC 算"发出去的字节流"，设备算落盘文件，**同一串字节必然相等**。

```sh
# 校验通过后修一次（热备份必然有 bitmap 计数偏差）
/bin/e2fsck -fy /run/android-data-rw/mrr-linux/arch-root.img   # 走 ramdisk 里带的静态 aarch64 e2fsck
sync
```

> 若第 1 步之后设备仍能进 Arch（说明 userdata 没被格式化），可跳过第 2 步。

### 第 3 步：启动

`reboot`。U-Boot 仍从 recovery 的 FIT 起，`mrr-start-arch` 通过第 2 节 11 条校验 → `mrr-switch-to-arch` → `switch_root` 进 Arch。

---

## 5. UUID 变了 / GPT 变了怎么办（本次最可能踩的坑）

脚本里的值是**硬编码默认值**，但挂载前会 `. /etc/arch-image.conf`，**配置文件里的同名变量优先**。
所以有两种做法，推荐 A：

### A. 改配置、重打 FIT（不需要设备侧算 CRC）

在 initramfs 的 `/etc/arch-image.conf` 末尾追加（值取格式化后的实测值）：

```sh
MRR_USERDATA_START=26062848
MRR_USERDATA_SECTORS=219480064
MRR_USERDATA_BYTES=112373792768
MRR_USERDATA_UUID=<格式化后的新 f2fs UUID>
```

然后按 `fit-mic4-smp2p13.its` 重打（`kernel.gz` + `initramfs` + `dtb` 三项），
重生成 `recovery-*.img`（前 32 MiB 头 + FIT），`fastboot flash recovery`。

### B. 把 f2fs UUID 改回 `f9cc368c-…`

`scripts/f2fs-uuid.py` 已把算法现场验证过（superblock 偏移 1024，UUID 在 +0x6C，CRC 在 +0xBFC，
`crc32_le(seed=0xF2F52010, sb[0:0xBFC])`）。但 **initramfs 里没有 python**，要在设备侧跑就得塞一个静态 aarch64 小工具。
只有"不想重打 FIT"时才值得这么做。

### 判断要不要改

| 情况 | start/sectors | UUID | 要做什么 |
|---|---|---|---|
| 魔改包只换 super 内容、不改分区表（**最可能**） | 不变 | 必然变 | 只需覆盖 `MRR_USERDATA_UUID` |
| 魔改包改了分区表 | 变 | 变 | 第 1/2/3 项全要覆盖，或刷回 `gpt-sda-head.bin` |

---

## 6. 失败排查（串口输出 → 原因）

| 输出 | 原因 | 处理 |
|---|---|---|
| `userdata GPT partition not found (start=26062848 size=219480064)` | 分区表变了 | 第 5 节 A |
| `userdata UUID mismatch` | f2fs UUID 变了 | 第 5 节 A 或 B |
| `userdata read-write mount failed; refusing to fall back` | 格式化出的 f2fs 不被 `mrr_f2fs_userdata` 接受 | 用模块自己的 mkfs 重格式化，或走 ud-meta 路径 |
| `ext4 UUID mismatch` | 镜像没写全 / 写坏 | 重传并比 sha256 |
| `arch image marker invalid` | 写到一半或写错文件 | 同上 |
| `ext4 mount failed` | 镜像有脏位图 | `/bin/e2fsck -fy` |

---

## 7. 状态

**已实测验证**
- recovery = `[0,32MiB)` 头 + `[32MiB,…)` FIT，`conf-1`，initrd 23,898,793 B
- userdata 实测内容：`mrr-linux/` 只有 2 个文件，无内核/initramfs
- 备份镜像 ext4 UUID / 卷标 / 容量 / 干净状态、`/etc/mrr-arch-image` 首行
- f2fs UUID 算法与偏移
- 备份 47 项 `gzip -t` 全通过

**未验证**
- 格式化后的新 userdata 能否被 `mrr_f2fs_userdata` RW 挂上（模块只接受华为布局的 f2fs）
- 魔改包是否改分区表（拿到刷机包后 `fastboot getvar all` + 读 GPT 即可确认）
- 16 GiB 注入的实机全流程（需设备在旁、串口在手）
