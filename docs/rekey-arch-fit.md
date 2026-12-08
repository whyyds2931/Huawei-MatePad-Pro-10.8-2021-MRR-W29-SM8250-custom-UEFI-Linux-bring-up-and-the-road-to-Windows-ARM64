# 格式化 userdata 之后重建 Arch 启动 FIT

刷魔改 super 时格式化 userdata 会让 Android 的 mkfs 生成全新的 f2fs UUID，
而 initramfs 里的 `bin/mrr-mount-arch` 是按 UUID 定位分区的：

```sh
MRR_USERDATA_UUID=f9cc368c-cfb2-41df-8948-cd34b2e739da   # 脚本默认值
...
[ "$uuid" = "$MRR_USERDATA_UUID" ] || fail "userdata UUID mismatch: $device ($uuid)"
```

UUID 一变，Arch 就起不来。`scripts/rekey-arch-fit.py` 就是解决这一步的：
改掉 initramfs 里那一个配置文件，重新打包 ramdisk，用**原封不动的内核和 DTB**
重打 FIT，再拼回完整的 96 MiB recovery 镜像。

## 用法

```bash
# 0) 先看清当前镜像里到底是什么
python3 scripts/rekey-arch-fit.py --inspect

# 1) 知道新 UUID（恢复 shell 里 blkid /dev/sda41 读到的），精确指定
python3 scripts/rekey-arch-fit.py --uuid 1a2b3c4d-5e6f-7a8b-9c0d-1e2f3a4b5c6d

# 2) 不知道新 UUID：接受 userdata 实际的 UUID，几何仍然严格校验
python3 scripts/rekey-arch-fit.py --uuid auto

# 3) 连分区表都变了（userdata 的起止扇区不同）时，一并写进配置
python3 scripts/rekey-arch-fit.py --uuid auto \
    --start 26062848 --sectors 219480064 --bytes 112373792768
```

产物落在 `out/fit-rekey/<uuid 前 8 位 | auto>/`：

| 文件 | 说明 |
|---|---|
| `fit-*.img` | 只含 FIT，约 38.92 MiB |
| `recovery-*.img` | 完整 recovery 镜像，96 MiB，给 fastboot 用 |
| `SHA256SUMS` | 两个镜像的校验值 |
| `_work/` | 拆出来的 kernel / ramdisk / DTB 与 `fit.its` |

刷入：

```bash
fastboot flash recovery "out\fit-rekey\auto\recovery-auto.img"
```

## 两种 UUID 模式

| 模式 | `arch-image.conf` | 行为 |
|---|---|---|
| `--uuid <值>` | `MRR_USERDATA_UUID=<值>` | 必须完全相等，与原逻辑一致 |
| `--uuid auto` | `MRR_USERDATA_UUID=auto` | 跳过 UUID 比对，靠 `PARTNAME=userdata` + 起止扇区 + 字节数定位 |

`auto` 不是"随便挂一块盘"：`find_userdata()` 仍然要求 `start` 和 `size`
逐扇区相等，只是不再要求 UUID 相同。即使格式化后 UUID 未知也不会挂错分区。

两种模式都会往 `mrr-mount-arch` 里加一个 `uuid_match()` 小函数，把三处
UUID 比较（`find_userdata` 的两个循环 + 挂载前的复核）统一走它。
精确模式下它的行为与原代码完全等价，只是保留以后改成 `auto` 的余地。

## 工具做了什么、没做什么

改的只有两个文件，都在 initramfs 的 cpio 里：

- `etc/arch-image.conf` —— 追加 `MRR_USERDATA_*` 段（原文件里本来没有，用的是脚本默认值）
- `bin/mrr-mount-arch` —— 插入 `uuid_match()`，替换三处比较

其余一律逐字节复制：

- cpio 里另外 955 个条目（共 957 个，busybox、e2fsck、f2fs 模块、mrr-* 脚本）原样保留
- FIT 的 kernel（`Image.gz`，16,772,468 B）和 DTB（135,597 B）原样复用
- recovery 镜像 `[0, 32 MiB)` 的 Android 头与 HarmonyOS 载荷原样复制

## 自检

脚本每次生成都会强制校验，任何一条不满足就报错退出、不产出文件：

1. 源 FIT 的三个 hash-1 属性都能对上自己的 data
2. 重打后 kernel / DTB 的 SHA-256 与源完全一致
3. 重打后 ramdisk 的 SHA-256 与新 ramdisk 一致，且 hash-1 属性同步
4. 从新 ramdisk 里解出的 `arch-image.conf` 确实带上了新 UUID（或 `auto`）
5. `uuid_match()` 确实存在于新 ramdisk 的 `mrr-mount-arch` 里
6. 新 FIT 不超过 32 MiB 之后的可用空间（64 MiB）
7. 拼好的 recovery 在 32 MiB 处确实是 FIT 魔数，且 totalsize 对得上
8. 输出镜像尺寸与源一致（100,663,296 B）

额外手工核对过的：

- 空转重打（三个组件原样喂回 mkimage）产物 40,808,292 B，与原 FIT
  **只差 3 个字节** —— 正是根节点 `timestamp`，证明重打流程可逐字节复现
- `mkimage -l` 能正常列出新 FIT，kernel hash 仍为 `e2503ebe…`
- `sh -n` 通过；`uuid_match()` 的 auto / 命中 / 不命中 / 未定义 四种分支都测过
- 新 recovery 的 `[0, 32 MiB)` SHA-256 为 `f0dc022e…`，与设备 `/dev/sda19`
  实测值一致

## 回滚

原镜像 `out/mic4-smp2p13/recovery-mic4-smp2p13.img` 未被动过，直接重刷即可：

```bash
fastboot flash recovery "out\mic4-smp2p13\recovery-mic4-smp2p13.img"
```

设备侧备份里也有 `C:\mrr-backup\partitions\recovery.img.gz`（1.7 MB 压缩）。
