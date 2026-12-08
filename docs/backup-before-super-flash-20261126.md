# 刷魔改 super 前的整机备份与恢复方案（2026-11-26 实测版）

> 本文所有结论都来自当次真机实测，不是推测。凡未验证的地方都明确标注。

## 0. 这次要面对什么

计划：刷入魔改 `super` + 格式化 `userdata` + 禁用 AVB。

对本项目的影响：

| 数据 | 位置 | 格式化 userdata 后 |
|---|---|---|
| Arch 根文件系统 | `userdata` 内文件 `/mrr-linux/arch-root.img`（16 GiB ext4，loop 挂为 `/`） | **全部丢失** |
| 启动门控 | `/mrr-linux/arch-boot.cfg` | 丢失 |
| 分区级启动组件 | boot / recovery / recovery_ramdisk / dtbo / vbmeta* / patch | 视魔改包而定 |
| userdata f2fs UUID | 分区 offset 1132 | **必然改变** |

结论：Linux 的一切都在 userdata 的那个 16 GiB 文件里，必须整盘搬到电脑。

---

## 1. 备份产物（已全部校验通过）

**位置：`C:\mrr-backup\`（不是 H 盘，H 盘空间不够）**

```
C:\mrr-backup\
├── partitions\                 23 个关键分区的 dd 备份（gzip -1）+ GPT 头   123 MB
├── recovery_ramdisk.img.gz     LUN0 36 MiB 分区（首次漏备，后补）            35 MB
├── rootfs\seg00..15.gz         Arch 根镜像 16 GiB，16 × 1 GiB 分段        7.7 GB
├── super\seg00..07.gz          super 分区 7.2 GiB，8 × 1 GiB 分段         4.4 GB
├── tools\e2fsck                aarch64 静态 ELF（从原厂 boot ramdisk 提取）
├── tools\fsck.f2fs             Android 版（动态，需 bionic linker）
├── tools\make_f2fs             Android 版（同上）
├── tools\_sb.bin               当前 userdata 的 4 KB f2fs superblock 原样
├── rootfs.sha256               拼接后的整盘 SHA-256
└── verify.sh                   一键校验全部产物的 gzip 完整性
```

**校验结果：45 个文件 `gzip -t` 全部通过，0 失败。**

### 分区清单

| 分区 | 大小 | 用途 |
|---|---:|---|
| `boot` (sde9) | 96 MiB | Android boot v2，内核 22.3 MB + ramdisk 0.5 MB |
| `recovery` (sda19) | 96 MiB | Android boot，kernel 字段 493 KB(gz) |
| `recovery_ramdisk` (sda20) | 36 MiB | HarmonyOS recovery（解压 66 MB，4090 文件） |
| `dtbo` (sde13) | 24 MiB | 设备树 overlay |
| `vbmeta` (sde12) | 1 MiB | **全局 AVB**，禁 AVB 必改 |
| `vbmeta_system/vendor/odm/cust/hw_product/recovery_vbmeta` | 各 1 MiB | 各分区 AVB |
| `patch` (sda30) | 256 MiB | FAT32 卷标 `MRR_ESP`，含旧 ESP 与诊断日志 |
| `persist` / `oeminfo` / `modemst1/2` / `fsg` / `fsc` / `devinfo` / `misc` / `reserved1` | — | 设备标识与射频校准，**不可丢** |

未备份（按需再补，都很小）：`ramdisk`(2 MiB)、`metadata`(16 MiB)、`cache`(104 MiB)、`log`(80 MiB)。

---

## 2. 传输通道：为什么最终用 WiFi 而不是"有线"

用户最初要求走 USB 有线。实测结果推翻了该直觉：

| 通道 | 实测吞吐 | 可靠性 | 结论 |
|---|---|---|---|
| USB CDC 串口 (COM28) | 2–7 MB/s | **压缩后 >500 MB 的段几乎必然丢字节**，gzip CRC 每次都不匹配；512 MiB 段有 2 段重试 4 次全败 | 不可用 |
| WiFi (SSH) | 原始 44–61 MB/s | **16 段零重传，全部一次通过** | 采用 |
| USB NCM 网卡 | 原始 61 MB/s（200 MiB / 3.24 s） | TCP 可靠，**Windows 免驱识别**（"UsbNcm Host Device"） | 恢复时首选 |

- CDC 失败根因在链路本身，缩小分段只能降低概率（64 MiB 段能过但速率掉到 2 MB/s），无法根治。
- 坑：`pkill -f 'dd if/dev/loop0'` 会匹配到执行它的 shell 自身，必须写成 `pkill -f '^dd if/dev/loop0'`。
- NCM 不需要装驱动：Windows 自带 `UsbNcm`，设备侧 `functions/ncm.usb0` 建好后自动出现在"以太网 2"，协商 426 Mbps。DHCP 未通时用链路本地地址 `169.254.x.x` 也能直接互通。

---

## 3. 备份镜像的完整性怎么验证（重要）

镜像被当作根文件系统挂载，**读的过程中内核仍在写**，所以：

- 设备端 `sha256sum /dev/loop0`（`da7c8d60…`）与本机拼接值（`b4e54f17…`）**必然不等**，这不能作为失败判据。
- 正确判据是 **e2fsck**：
  - `e2fsck -fn` 报 bitmap checksum / free count 偏差 —— 这是典型热备份现象，不是数据损坏
  - `e2fsck -fy` 一次修复后，5 个 pass 全部干净，**334444 个文件**，结构完好
  - `debugfs` 直接读取验证：`plasmashell`(1.12 MB)、`kwin_wayland`(1.72 MB)、`/home/mrr`(uid 1001)、455 个 pacman 包、`etc` 时间戳 26-Nov 17:43

**结论：备份可用，但恢复流程必须包含一次 `e2fsck -fy`。**

修复命令（WSL 里可直接跑）：

```bash
# 拼接
for f in seg*.gz; do gzip -dc "$f"; done > arch-root.img
# 修复
e2fsck -fy arch-root.img
```

---

## 4. 恢复的最大障碍：userdata 的 f2fs UUID 被写死

`mount-arch-image.sh:132` 和 `mrr-mount-desktop` 都**硬校验**：

```sh
[ "$uuid" = "$MRR_USERDATA_UUID" ] || fail "userdata UUID mismatch"
# MRR_USERDATA_UUID=f9cc368c-cfb2-41df-8948-cd34b2e739da
```

格式化 userdata 后 UUID 必变，**镜像完整写回也挂不上**。

### 已实测确认的 f2fs 结构

| 项 | 值 |
|---|---|
| superblock 起始 | 分区 offset **1024** |
| UUID 字段 | 结构体 0x6C → 分区绝对 offset **1132**（16 字节） |
| CRC 字段 | 结构体 **0xBFC** |
| CRC 算法 | `crc32_le(seed=0xF2F52010, data=superblock[0:0xBFC])`，反射多项式 `0xEDB88320` |
| 现场验证 | 计算值 `0x8A44F668` 与存储值**完全吻合** |

所以 UUID 可以精确改写，改完重算 CRC 写回 offset 0xBFC 即可。**这一步可以在 PC 上算好，设备只需收写 20 字节。**

### 当前 userdata 的 f2fs 参数（重建时必须匹配）

```
sector size   4096   (log_sectorsize=12，非默认 512)
block size    4096
block_count   27435008  (104.66 GiB)
segment_count 53583
seg ckpt/sit/nat/ssa = 2/4/116/105
main_blkaddr  116736
checksum_offset 0xBFC
```

用 WSL 的 `mkfs.f2fs` 生成同参数镜像的**可行命令**（已验证 sector size=4096、total sectors=27435008 与设备一致）：

```bash
truncate -s 112373792768 /root/ud.img
L=$(losetup -f --show -b 4096 /root/ud.img)   # -b 4096 是关键，普通文件默认 512
mkfs.f2fs -U f9cc368c-cfb2-41df-8948-cd34b2e739da -l MRRUSER -f "$L"
losetup -d "$L"
```

> 注意：`mkfs.f2fs -w 4096` **不生效**（那是别的用途），必须用 `losetup -b 4096`。

---

## 5. 尚未确认的一件事（影响恢复路径选择）

内核报告 `Freeing initrd memory: 23336K`（约 22.8 MB），但：

- `boot`(sde9) 的 ramdisk 只有 **0.5 MB**（解压后仅 `e2fsck` + `fstab.qcom`）
- `recovery`(sda19) 的 ramdisk 也是 **0.5 MB**
- `recovery_ramdisk`(sda20) 是 **34.6 MB** 的 HarmonyOS 系统（4090 文件，含 apex/3rdmodem），不是 Arch
- 内核里**没有**内嵌 cpio initramfs
- ESP 里的 `INITRD.IMG` 是 **11-14 的诊断版**（挂 `desktop.img`），且设备**不是 UEFI 启动**（`/sys/firmware` 无 efi）

**即：Arch 那份真正生效的 initramfs 尚未定位。** 它决定了"改 UUID 校验"这条路能否直接改文件实现。

确认方法：重启一次，用串口抓完整启动日志（会打印 initrd 加载地址与大小、以及 initramfs 里的 `echo` 输出）。**这一步尚未执行**——重启有失联风险（当前 SSH 走 WiFi），需用户在设备旁配合。

---

## 6. 恢复路径

### 路径 A：HarmonyOS 格式化后的 userdata 未加密（最简单）

1. fastboot 刷回全部原分区（含 `boot`、`recovery_ramdisk`、`dtbo`、`vbmeta*`）
2. 挂上 userdata（Arch 侧或临时环境），重建 `/mrr-linux/`
3. 写入 `arch-root.img`（16 GiB）与 `arch-boot.cfg`
4. 读 4 KB superblock → PC 改 UUID + 重算 CRC → 写回 20 字节
5. 启动

### 路径 B：userdata 被 FBE 加密（Arch 读不了）

需要在 PC 上构造完整 userdata 镜像，`fastboot flash userdata` 直刷：

- f2fs 元数据压缩后**只有 1.17 MB**（256 MB 采样里绝大部分是空洞）
- 数据部分为 `arch-root.img`，位于 `main_blkaddr`(116736×4096 ≈ 478 MB) 之后
- 分区 112 GB 直接 raw 传输不现实，需转 Android sparse 格式（don't-care 块跳过）

### 路径 C：不保留 HarmonyOS，userdata 直接改用 ext4

`root=/dev/sda41 rootfstype=ext4` 写进 boot.img 的 cmdline，彻底摆脱 f2fs 与 UUID 校验。
代价：HarmonyOS 无法再使用 userdata，且需要重打包 boot.img。

> 三条路都需要先确认第 5 节那个 initramfs 的位置，否则连"改哪一行校验"都无从下手。

---

## 7. 已就绪的零件

| 零件 | 状态 |
|---|---|
| 全部原分区备份 | ✅ 45 文件全校验通过 |
| Arch 根镜像 | ✅ e2fsck 修复后 5 pass 干净 |
| super 原厂镜像 | ✅ 8 段零失败 |
| `e2fsck` aarch64 静态 | ✅ 提取自原厂 boot ramdisk，无需任何库 |
| f2fs UUID 改写算法 | ✅ 现场验证通过（offset 1132 + CRC 0xBFC） |
| f2fs 重建参数 | ✅ 已能生成与设备一致的 4096 扇区镜像 |
| NCM 免驱恢复通道 | ✅ Windows 自动识别，426 Mbps |
| 恢复 initramfs | ❌ 待做（需先定位原 initramfs） |
