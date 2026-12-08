# userdata f2fs 卡死 → 救援记录（2026-11-28）

## 症状
- 设备卡在 initramfs 诊断 shell（`MRR-W29#`，`/bin/sh`，无 systemctl）。
- `/run/arch-start.log`：`mount: mounting /dev/sda41 on /run/android-data-rw failed` +
  `MRR arch: userdata read-write mount failed; refusing to fall back`。
- `dmesg`：`F2FS-fs (sda41): MRR append reject flags=0x1044 pack=4 append=0 blks_per_seg=512`
  → `MRR append journal failed -117` → `build_curseg failed: -117`。

## 关键事实（踩过的坑）
1. **两个定制模块把 fs type 改名了**：`f2fs_mrr_userdata.ko` → `-t mrr_f2fs_userdata`，
   `f2fs_mrr_ro.ko` → `-t mrr_f2fs_ro`。用 `-t f2fs` 只会得到 `No such device`，容易误判成“分区不存在”。
2. 正常挂载参数见 `scripts/mount-arch-image.sh`：
   `insmod f2fs_mrr_userdata.ko enable_userdata_write=1` +
   `blockdev --setrw` +
   `mount -t mrr_f2fs_userdata -o rw,nodiscard,background_gc=off`。
   少了 `rw`/`setrw` 时模块会以 `readonly=1` 走只读路径，同样报 -117。
3. 这次 -117 的根因不是 SIT/数据坏，而是 **CP 里 append-journal 标志与 append 计数不一致**
   （`flags=0x1044` 而 `append=0`）。上游 `fsck.f2fs`（-a / -f 都跑过，rc=0，全部 Ok）
   只修了 SIT types，不会清这个私有标志。
4. 把它“解开”的办法：**用上游 f2fs 挂一次再正常 umount**，CP 被重写后
   `MRR userdata curseg restored nat=38 sit=6`，定制写模块随即恢复正常。

## 执行步骤（全部通过串口完成，未刷机）
initramfs 里没有 `fsck.f2fs`，用串口送进去：
1. WSL 取 Alpine aarch64 包：`f2fs-tools-1.16.0-r3.apk` + `f2fs-tools-libs`，
   打包成 `fsck.f2fs` + `lib/libf2fs.so.10`（`/lib/ld-musl-aarch64.so.1` 设备自带）。
2. `H:\matepad-linux\.scratch\serial-send.ps1`（base64 分块，`stty -echo`，512 字符/块，70ms 间隔）
   把 tar.gz 送进 `/run/f2fs.b64`；校验 sha256 后 `base64 -d | tar -xzf /run/f2fsx`。
3. `LD_LIBRARY_PATH=/run/f2fsx/lib /run/f2fsx/bin/fsck.f2fs -a -y /dev/sda41`（17s，全 Ok），
   再 `-f -y` 复跑一次（也是 17s，rc=0）。
4. 修不动时用上游模块（见下），挂上 → `umount` → 再换回定制模块。

## 上游 f2fs 模块（关键救援件）
- 源码树里已有 aarch64 的 `f2fs.ko`（`/home/whyyds/matepad-linux-kernel/fs/f2fs/f2fs.ko`），
  但 vermagic 是旧提交 `7.2.0-g71f4068cb254-dirty`，运行内核是 `7.2.0-g9814fb2a88ea-dirty`。
- `CONFIG_MODVERSIONS` 未开、`.ko` 无 `__versions` → 直接改字符串后可用：
  `aarch64-linux-gnu-strip --strip-debug`（5.2MB→746KB），
  再把 `7.2.0-g71f4068cb254-dirty` 换成 `7.2.0-g9814fb2a88ea-dirty`。
- 设备上：`rmmod f2fs_mrr_*; insmod /run/f2fs-stock.ko; mount -t f2fs /dev/sda41 /run/ud6`
  → 成功（`Mounted with checkpoint version = 553ff201`），quota 报 -3 可忽略。
- **务必 `umount` 后再 `rmmod f2fs`、`insmod` 定制模块**，否则 CP 不落盘。

## 结果
- `/mrr-linux/arch-root.img` 完好，16 GiB；userdata 104.7 GiB 用了 20.6 GiB。
- 定制模块重新可写挂载：`MRR userdata curseg restored nat=38 sit=6`。
- `misc`(sda4) 里临时写的 `bootonce-bootloader` 已用 `/run/misc.bak` 还原成 `boot-recovery`。

## 待办
- v8/v9 恢复包（`out/arch-flash-camss-v8|v9`）仍未刷；v9 = v8 相机诊断 + 带 fsck 的 ramdisk，
  FIT 内 ramdisk sha256 已核对（`d86dce1d…462b9a`）。等设备回桌面后再走 fastboot。
- 长期建议：initramfs 里常驻 `fsck.f2fs`（overlay 目录 `.scratch/overlay-v9`），
  遇到同类 -117 不必再从串口传工具。
