# storage-v1 实现与实机验收（2026-12-06）

状态：已刷入，完成真机 16→20 GiB 扩容和两轮 Linux→鸿蒙→Linux 往返；
自动排队模式 `next-boot` 已启用，当前无待执行扩容。
这是 `dynamic-storage-coexistence-20261206.md` 设计的实施记录；设计里的拟定
JSON 路径和 `--target 20GiB` 接口不是实际命令。

## 实际实现

- `scripts/mrr-storagectl.c`：静态 ARM64 维护程序，固定 userdata geometry、
  根镜像 UUID/标签、inode/generation 和路径绑定；拒绝已关联 loop 的离线操作。
- `scripts/build-storage-v1.py`：在已验收 v12 geometry 镜像上增量打包；
  kernel、DTB、全部驱动模块逐字节不变，恢复分区前 32 MiB 不变。
- 保留 `/run` 到 Arch；外层位于 `/run/mrr-storage/userdata`。
  `/run/initramfs/userdata-anchor` 保留关机用的 userdata 挂载引用。
- RAM 关机环境含 BusyBox **及 musl 运行库**，另有独立 glibc 工具闭包。
  systemd 可把原挂载移动到 `/oldroot/run/shutdown/mounts/<随机名>`，所以按
  mountinfo 的真实设备号迁出全部外层挂载，再卸载旧根、detach loop、卸载外层。
  只有全部完成才输出 `MRR_STORAGE_SHUTDOWN_CLEAN`，失败保留诊断 shell。
- `mrr-storage-monitor.timer` 每 5 分钟检查；连续 3 次使用率 ≥85% 或可用量
  <2 GiB 才提示/排队。步长 4 GiB，上限 48 GiB。不会自动重启。
- 共用 userdata，不更改 GPT/super，不访问鸿蒙加密应用数据。
  最少保留 max(12 GiB, userdata 总量 10%)，另留 max(2 GiB, 3%)；
  无未验证的 allocation credit。稀疏镜像不是跨系统的硬预留。

## 命令与持久化格式

命令须使用 root/sudo，容量参数为十进制**字节**：

```sh
mrr-storagectl status
mrr-storagectl plan 21474836480
mrr-storagectl request-backup 21474836480
mrr-storagectl cancel
mrr-switch-system linux
```

`request-backup` 在下一次正常 Linux 启动中先做离线健康检查，生成同一事务
的完整稀疏备份，逐字节验证、fsync 后才扩容。申请时和执行时都额外计算备份
的空间预算。备份保留为 `storage-state-v1/root-before-<事务ID>.img`，不会自动删除。
本机备份仍与原文件共用 UFS，需另导出到电脑才能覆盖整盘故障风险。

`request` 只申请扩容，不增加完整备份；首次实机扩容使用 `request-backup`。
`apply` 由早期启动调用；`recover` 仅供离线诊断，不能在线使用。resize 阶段中断
不盲目重复 resize；只有离线检查证明已到目标容量，才允许补记完成。
返回值 0 为完成/正常，10 为未开始请求因空间/供电延期，20 为必须诊断。

数据目录为 userdata 上的 `mrr-linux/storage-state-v1`，权限 0700：

| 文件 | 用途 |
|---|---|
| `journal.0`, `journal.1` | 固定布局二进制记录，版本 1、序号、CRC32、事务 ID、文件身份、尺寸、阶段；不是 JSON |
| `manager.lock` | flock 的持锁 FD；子检查进程继承，不能按文件是否存在判定正在运行 |
| `tool.log` | 离线检查和扩容输出，持续追加 |
| `root-before-<id>.img` | 已核验离线备份；`.partial` 是未完成备份 |

两代记录任一损坏均停止维护，不退回较旧记录猜测。通过 fsync 文件、原子 rename、
fsync 目录、syncfs 外层发布。当前记录布局供同平台版本使用，不是通用磁盘交换格式。

```sh
# 只提示 / 下次启动自动排队 / 关闭监测（均不自动重启）
printf 'notify\n' >/etc/mrr-storage-mode
printf 'next-boot\n' >/etc/mrr-storage-mode
printf 'off\n' >/etc/mrr-storage-mode

# 有序退出；只修改 misc 的 BCB command[32]，完整备份并核验其余字节
mrr-switch-system linux       # recovery
mrr-switch-system harmonyos   # 清 BCB command，再正常 reboot
mrr-switch-system fastboot    # bootloader
```

实测普通 reboot 会因为残留 `boot-recovery` 再进入 Linux。因此切换助手在本机
geometry 验证后，备份完整 2 MiB misc，只写 command 前 32 字节并逐字节回读其余部分。
Linux 选择写 `boot-recovery`；鸿蒙选择清零 command。未知启动请求拒绝覆盖。
备份位于 `/var/lib/mrr-storage/boot-state/misc-<随机ID>.bin`。没有擦除整块 misc，
没有写 boot、super、其他分区或改写 recovery/vbmeta 来切换系统。

HarmonyOS 端现有入口为 `adb reboot recovery`。未实现通用无电脑选择菜单，
也不保证鸿蒙 OTA 或恢复出厂保留 Linux 镜像/启动入口。

## 测试与发现

- WSL 实际 ext4：16 项通过，涵盖数据保留、备份、预算边界、身份替换、锁、
  symlink/hardlink、loop占用、记录损坏、供电/空间延期、每阶段进程中断和幂等。
- BCB 选择器：3 项测试通过，覆盖支持的切换、32 字节范围、其余数据保留、
  未知请求和错误分区长度拒绝。
- 桌面监测：5 项隔离策略测试通过，覆盖连续三次低空间才排队、健康样本清零、
  只提示模式/预算不足不排队、错误根/状态不可读停止、维护中断不新增任务；
  允许的命令限定为 status/plan/request，没有重启或在线扩容调用。
- ARM64 QEMU：真实 Arch systemd 262 关机程序，当前 7.2 内核与当前 F2FS
  源码（仅改变 QEMU 设备白名单）；华为 4.19 内核重新挂载检查。
- 旧 QEMU COW 模块不等同当前真机模块，断电后出现 -117；已经停用该旧测试
  模块。当前 QEMU 专用模块只能进入测试归档，绝不能进入刷机载荷。
- 真机独立 64→96 MiB 镜像通过，128 KiB 随机数据扩容前后相同、离线检查
  和 loop 只读挂载通过。日志 `out/storage-v1/device-fixture.log`。
- QEMU 强制终止只模拟已选边界的虚拟机掉电，不等同真实 UFS 随机断电、
  ENOSPC/EIO 全矩阵或 resize 内部每一次写入中断。

重现命令（WSL）：

```sh
python3 tests/test_storagectl.py  # root：loop 测试
python3 scripts/build-storage-v1.py
python3 tests/build_storage_qemu_module.py
python3 tests/run_storage_qemu.py  # root；镜像仅在 /home/whyyds/mrr-storage-qemu-v1
```

当前只实现离线增长；在线扩容、缩小镜像、discard/punch-hole 回收未开放。
旧 `resize-linux-image.sh` 不是新管理器的前端，不应用于受管理的设备根镜像。

## 部署结果

已刷入 `out/storage-v1/recovery-storage-v1.img`，回读分区 SHA256：
`f36c18896fb4bbbb11f7fc831606aa016ebb76968d5180b809ffe9262254036f`。
kernel/DTB/所有驱动模块均保持 v12 geometry 基线；只刷 recovery，保留现有 vbmeta。
构建 manifest 的 `candidate` 表示构建器本身不执行部署，不代表该载荷尚未刷入。

首次新版启动 boot ID `4f9cddd6-b2fd-47a5-b6a9-98361311a537`，
systemd running、0 failed、KWin 正常；串口 COM30，SSH 可用。
路由器会重新分配 Wi-Fi 地址，实际使用过 .223/.173/.174；通过串口查询，
不能把旧地址 SSH 失败误判为启动失败。

首次根扩容：

- 事务 ID `1d8c0bfe173a4280d7272f1d1a38e85e`，seq 9 `COMMITTED`。
- 镜像长度和 ext4 容量均为 21,474,836,480 字节（20 GiB）。
- `/` 显示 20G、已用 13G、可用约 7.3G；外层可用 52,073,988,096 字节。
- 扩容后 boot ID `ce481fb3-816c-4694-b8a8-d27a76d54e3b`，running、0 failed、
  KWin 和 11 个触摸/音频/外设/传感器/背光/USB 服务 active。
- 随机哨兵、fstab、GPU 固件与控制器 SHA256 均与扩容前一致；不是重新部署旧 rootfs。
- 再次 Linux 启动 boot ID `bb6e0861-97d5-4039-b7c0-66f3a6c27168`，未重复增长。
- 完整离线备份保留在 userdata 的
  `mrr-linux/storage-state-v1/root-before-1d8c0bfe173a4280d7272f1d1a38e85e.img`，
  长度 17,179,869,184 字节；再次独立 `e2fsck -fn` 返回 0。
  SHA256 `fff48e85ec9248536da1973d18f779a5329577ffb9880eeb45ba3db3b17aeec3`。
  此备份尚未导出到电脑，不得描述为异盘备份。

日志：`logs/storage-v1-first-boot.txt`、`storage-v1-first-runtime.txt`、
`storage-v1-growth-live.txt`、`storage-v1-growth-progress.txt`、
`storage-v1-growth-verified.txt`，以及 `out/storage-v1/device-growth-request.log`。
QEMU 结果与该 recovery 哈希绑定：`out/storage-v1/qemu-result.txt`。

### 两轮双系统往返和自动模式验收

用户打开调试后，ADB 已授权，鸿蒙报告 `sys.boot_completed=1`，版本
`MRR-W29 4.3.0.196(C00E100)`，userdata 正常可读写。
首次尝试 `/sdcard/Download` 不存在，因此实际测试文件写在 shell 可用的
`/data/local/tmp`，没有把这次路径错误描述成存储写入故障。

1. 第一轮从鸿蒙执行 `adb reboot recovery` 返回 Linux，boot ID
   `e3fdbe10-8351-436a-b02e-bc7113e6d430`；容量 20 GiB，原测试文件和关键
   配置/固件哈希全部通过，seq 仍为 9，桌面 running，无失败服务。
2. Linux 写入新的 `/var/lib/mrr-storage/roundtrip2.txt` 后通过
   `mrr-switch-system harmonyos` 正常退出。鸿蒙再次报告启动完成，前次写入
   `/data/local/tmp/mrr-storage-coexistence-test.txt` 的内容保留；再次写入测试也成功。
3. 再执行 `adb reboot recovery`，Linux boot ID
   `a729bfa5-0b90-4450-a06a-447d43a4bb12`；新旧哨兵、配置和固件校验通过。
   镜像与 ext4 均为 21,474,836,480 字节，seq 9 COMMITTED 未变化。
   KWin/Plasma、11 个外设相关服务 active，USB UDC configured，串口 COM30，
   SSH 正常（本轮 DHCP 地址 `192.168.1.122`），systemd running / 0 failed。
   recovery 回读哈希仍与已刷版本一致。

外层可用 52,202,332,160 字节，Linux 可用约 7.3 GiB。以上验证覆盖系统启动、
测试数据读写及服务状态，不代表每次往返都重新试听音频或实测全部外设，也不覆盖 OTA。

完成上述验收后把 `/etc/mrr-storage-mode` 从 notify 改为 **next-boot**，旧值
备份于 `/var/lib/mrr-storage/mode-before-autogrow`。timer enabled/active，手动运行
两次监测服务均成功，低空间计数为 0，事务仍 seq 9 COMMITTED，没有申请新的扩容。
策略为每 5 分钟采样，连续 3 次 ≥85% 使用率或 <2 GiB 可用时，预算允许才申请
下一次正常 Linux 启动 +4 GiB（上限 48 GiB）。不自动重启，不在线 fsck/resize。
鸿蒙侧可继续使用共享空间，实际执行前会重新核对容量和供电，不足则延后。

证据：`logs/storage-v1-harmony-roundtrip1.txt`、`storage-v1-harmony-sentinel.txt`、
`storage-v1-roundtrip1-linux.txt`、`storage-v1-harmony-roundtrip2.txt`、
`storage-v1-roundtrip2-linux.txt`、`storage-v1-final-runtime.txt`、
`storage-v1-autogrow-enabled.txt`。策略测试：`tests/test_storage_monitor.py`。
最终部署状态：`out/storage-v1/deployment.json`。
