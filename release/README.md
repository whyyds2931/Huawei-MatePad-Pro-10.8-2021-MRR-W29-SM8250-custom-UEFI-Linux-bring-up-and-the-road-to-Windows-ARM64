# release/ — 唯一最终版本

> 状态：权威（2026-12-08 整理）
> 本目录是项目**唯一对外发布的版本入口**。`out/` 里的同名文件是构建现场，本目录是归档副本，两者哈希一致。

## 1. 先看哪个

| 目录 | 日期 | 是什么 | 什么时候用 |
| --- | --- | --- | --- |
| `final-2026-12-05/` | 2026-12-05 | **当前真机在跑的系统**：v12 内核/DTB + 12-01 从设备导出的 rootfs + geometry-locked userdata F2FS 模块 | 要恢复到"现在这台机器"的状态，用它 |
| `v12-2026-11-30/` | 2026-11-30 | v12 发布基线：`recovery` + `recovery_vbmeta`（解锁版，Flags=3） | `final-2026-12-05` 的上游构建基线；需要一对匹配的 vbmeta 时用它 |

两份都只写 `recovery` / `recovery_vbmeta`，**不动 super / userdata / boot / patch**。

## 1.1 在线下载（GitHub Releases）

镜像不进 git（内含 adsp/slpi/cdsp 等厂商 blob），以 release 附件形式分发，仓库里只留 `SHA256SUMS` 与 `STATUS.txt`：

| Release | 附件 |
| --- | --- |
| [`final-20261205`](https://github.com/whyyds2931/Huawei-MatePad-Pro-10.8-2021-MRR-W29-SM8250-custom-UEFI-Linux-bring-up-and-the-road-to-Windows-ARM64/releases/tag/final-20261205) | `recovery-v12-geometry-userdata.img` + `SHA256SUMS` |
| [`v12-20261130`](https://github.com/whyyds2931/Huawei-MatePad-Pro-10.8-2021-MRR-W29-SM8250-custom-UEFI-Linux-bring-up-and-the-road-to-Windows-ARM64/releases/tag/v12-20261130) | `recovery-consolidated-v12-usb-dual-probe60.img`、`recovery_vbmeta-…-unlocked.img`、`SHA256SUMS` |

直链前缀：`https://github.com/whyyds2931/Huawei-MatePad-Pro-10.8-2021-MRR-W29-SM8250-custom-UEFI-Linux-bring-up-and-the-road-to-Windows-ARM64/releases/download/<tag>/<文件名>`

## 2. 校验

```bash
cd final-2026-12-05 && sha256sum -c SHA256SUMS
cd ../v12-2026-11-30 && sha256sum -c SHA256SUMS
```

| 文件 | SHA-256 |
| --- | --- |
| `final-2026-12-05/recovery-v12-geometry-userdata.img` | `c6e6a64fa7c215bb2e8e5caa54e4033fe67dc801188d750f508368cd449ab2ec` |
| `v12-2026-11-30/recovery-consolidated-v12-usb-dual-probe60.img` | `f178361099ab187321f8678554ca29507a440f9805fcdfa31763318a81518f64` |
| `v12-2026-11-30/recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img` | `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58` |

## 3. 刷入

设备已解锁 fastboot：

```bash
fastboot flash recovery_vbmeta recovery_vbmeta-consolidated-v12-usb-dual-probe60-unlocked.img
fastboot flash recovery        recovery-v12-geometry-userdata.img
fastboot reboot
```

两条必须**成对**：重打的 recovery 哈希已变，配原厂 `Flags=2` 的 vbmeta 会直接黑屏（连内核都不跑）。
只刷 `recovery` 而跳过 vbmeta，是这一步最常见的翻车方式。

## 4. 别做的事

- 不要对**正在使用的** loop 承载的 `arch-root.img` 做 `fsck` 或就地覆盖。
- 不要把这两份镜像写到 `boot` / `patch` / `super` / `userdata`。
- `final-2026-12-05` 是"恢复包"，不是"新版本"；它和 v12 的内核/DTB 完全相同
  （kernel `7e9947b9…`、dtb `6f6c6a4c…`），差别只在 initramfs 里三项：
  `etc/arch-image.conf`、`bin/mrr-mount-arch`、`lib/modules/f2fs_mrr_userdata.ko`。

## 5. 相关文档

- 当前状态与恢复来源：`docs/restore-latest-20261205.md`
- 恢复流程（唯一权威）：`docs/restore-procedure.md`
- v12 版本演进：`docs/consolidated-v12-usb-20261130.md`
- 存储与扩容：`docs/storage-v1-implementation-20261206.md`

完整 rootfs（17 GiB 展开）不在本仓库，备份在 `E:/mrr-w29-backup/restore-latest-20261205/arch-root-restored.img`。
