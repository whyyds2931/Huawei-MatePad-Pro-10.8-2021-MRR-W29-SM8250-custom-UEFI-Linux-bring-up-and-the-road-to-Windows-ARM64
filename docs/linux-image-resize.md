# Linux 镜像手动扩容手册（Phase 3）

日期：2026-11-19
适用范围：`/data/mrr-linux/arch-root.img`（以及任何同为 ext4-on-文件 的 Linux 镜像）

2026-12-06 补充：设备自动扩容的实施设计以
[`dynamic-storage-coexistence-20261206.md`](dynamic-storage-coexistence-20261206.md)
及 [`storage-v1-implementation-20261206.md`](storage-v1-implementation-20261206.md)
为准。storage-v1 已打包独立的检查/扩容运行库；本页旧宿主脚本
不具备完整的 userdata 保留空间策略或跨重启事务恢复，不能直接启用为真机自动任务。

## 1. 设计约束

来自 `docs/linux-architecture-audit-and-roadmap.md` §7，逐条对应到实现：

| 约束 | 实现 |
|---|---|
| 先人工触发，再谈自动 | `ARCH_AUTO_RESIZE=0`，扩容必须显式执行命令 |
| 只增不减 | 目标小于当前大小时直接拒绝（`resize2fs` 成功后无法靠 truncate 回退） |
| 参数化阈值/步长/上限 | 全部来自 `config/arch-image.conf` |
| 默认不用 `fallocate` | 只用 `truncate`，避免立即向 F2FS 预留真实空间、破坏稀疏性 |
| 扩容前保存超级块与容量信息 | 备份主超级块到 `out/resize/`，并记录块数/UUID/状态 |
| 失败保持卸载、不自动重试、保留日志 | 任一步失败即退出，日志留在 `out/resize/`，镜像保持未挂载 |
| 锁与操作日志 | `<image>.resize.lock` 单写者锁 + 逐步时间戳日志 + manifest |

## 2. 宿主侧扩容（已验证，可立即使用）

不需要 root、不需要 loop、不需要挂载：`resize2fs` 可以直接作用于普通文件。

```bash
# 预演：不修改镜像；当前脚本仍写日志、锁和超级块备份
scripts/resize-linux-image.sh --image out/arch-v1/arch-root.img --dry-run

# 按配置步长增长（默认 +4 GiB）
scripts/resize-linux-image.sh --image out/arch-v1/arch-root.img --yes

# 指定目标容量
scripts/resize-linux-image.sh --image out/arch-v1/arch-root.img --size 20GiB --yes
```

执行顺序（与路线图 §7 的顺序一致）：

```text
锁 → 卸载检查（/proc/mounts、losetup、findmnt）
   → 记录前状态（逻辑大小、实际占用、UUID、块数、ext4 状态）
   → 备份主超级块
   → e2fsck -fn（只读预检）
   → 目标容量与上限校验、宿主剩余空间校验
   → truncate（稀疏增长）
   → losetup --set-capacity（仅当镜像已挂到 loop）
   → e2fsck -f
   → resize2fs
   → 核验：逻辑大小、UUID 未变、块数增大、e2fsck -fn 干净
   → 写 manifest
```

### 2.1 输出

```
out/resize/resize-<utc>.log             完整操作日志
out/resize/resize-<utc>.manifest        前后容量、块数、UUID、超级块备份路径
out/resize/superblock-<name>.<utc>.bin  主超级块备份（1 KiB）
```

### 2.2 已知限制

- 只处理"文件里的 ext4"。若镜像被挂成 loop 且 ext4 已经 mount，脚本会拒绝执行；
  真机上必须先停桌面并卸载。
- 脚本校验的是**宿主**文件系统剩余空间。真机上真正要校验的是 Huawei userdata
  的剩余空间，这一项由 `install-arch-image.sh` 与后续的设备侧脚本负责。
- 扩容不会调整 userdata；只是让镜像本身变大，因此 userdata 必须有对应余量
  （`ARCH_RESIZE_USERDATA_RESERVE`，默认 8 GiB）。

## 3. 设备侧扩容（尚未实现，需真机）

本页离线扩容流程需要在镜像未挂载时运行 `e2fsck`/`resize2fs`。
最初编写本页时，initramfs 不含 e2fsprogs。2026-12-06 核对当前 v12 载荷已有 e2fsck，
仍缺 resize2fs；设备侧有两条路：

1. **推荐**：把 `e2fsprogs`（musl 版）及其依赖打进 initramfs，在诊断 shell 里执行
   与宿主侧相同的顺序。所需包可从 Alpine 仓库取，`resize2fs` 只依赖
   `libcom_err/libuuid/libblkid/libe2p/libext2fs` 与 musl。
2. **临时**：把镜像取到宿主机扩容后再写回。16 GiB 级别的传输代价很高，只适合
   小规模验证；写回前必须校验 sha256，并保证设备侧已卸载。

在这两条路径落地之前，**不要**在真机上尝试扩容。这也是 `ARCH_AUTO_RESIZE` 默认
为 0 的原因。

## 4. 离线自测

自测在镜像**副本**上进行，不触碰交付产物：

```bash
bash scripts/test-resize-linux-image.sh
```

自测覆盖（2026-11-19 实跑结果：13 条断言全部通过）：

| 用例 | 期望 | 结果 |
|---|---|---|
| `--dry-run` | 返回 0，镜像大小不变 | PASS |
| 增大 2 GiB（16 → 18 GiB） | 逻辑大小 +2 GiB，块数 4194304 → 4718592，UUID 不变，`e2fsck -fn` 干净 | PASS |
| 目标小于当前（12 GiB） | 拒绝执行，镜像不变 | PASS |
| 超过 `ARCH_IMAGE_MAX_SIZE`（64 GiB） | 拒绝执行 | PASS |
| 并发调用 | 第二个进程因锁失败 | PASS |
| 主超级块被清零的镜像 | 预检拒绝，且不对镜像做任何修改 | PASS |

结果写入 `out/arch-v1/resize-selftest.txt`。

注意：真实镜像的 `resize2fs` 一次性把 18 GiB 文件系统的元数据铺开，
在宿主 ext4 上耗时约 10 秒；在 Huawei F2FS 上会更慢，并且会真实占用 userdata
空间（不再是纯稀疏）。这是扩容本身的代价，不是脚本问题。
