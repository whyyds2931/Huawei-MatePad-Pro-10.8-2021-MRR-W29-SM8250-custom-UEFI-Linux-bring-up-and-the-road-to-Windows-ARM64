# System Monitor（plasma-systemmonitor）显示修复（2026-11-26）

设备：Huawei MatePad Pro MRR-W29（Arch Linux ARM，Plasma 6.8.3，ksystemstats 6.8.3-1）
现象：Overview 页 GPU 圆环空、Disks 面板空、顶部红条 “This page is missing some sensors … Fix…”，其他数值疑似不准。

## 1. 三层原因

| 层 | 问题 | 证据 |
|---|---|---|
| 服务层 | 打开监视器时 `plasma-ksystemstats.service` 处于 inactive(dead)，所有面板显示旧值/空值 | `pgrep -af ksystemstats` 为空；`systemctl --user status` inactive |
| 配置层 | 页面引用了本机不存在的传感器 id：GPU 用 `gpu/all/usage`，Disks 用 `disk/(?!all).*/used` | `allSensors()` 里 gpu 只有裸节点 `gpu` + 两个 lmsensors 温度；disk 只有 `disk/all/*` 与 `disk/sdX/{name,total,read,write}`，**没有任何 `used`** |
| 语义层 | 订阅制采样：未订阅的传感器 `sensorData()` 返回 0 或缺项，容易被误判为“传感器坏了” | 同一进程内 `subscribe`+等待+`sensorData` 时温度返回 27.8/29.3 ℃；busctl 一次性调用则返回 0 |

补充：`disk/all/*` 全部无值——根文件系统是 `loop0`（`/mrr-linux/arch-root.img`），Disk 插件只统计已挂载的物理磁盘，所以“磁盘占用率”在本机根本采不到。

## 2. 实际可用的真值（已逐项校验）

- CPU：`cpu/all/usage`、`cpu/cpuN/{usage,frequency}`（cpu0-3 300–1804.8 MHz、cpu4-6 710.4–2419.2 MHz、cpu7 844.8–3187.2 MHz）
- 内存 / Swap：`memory/physical/{used,total,usedPercent}`、`memory/swap/{used,total}`（本机无 swap，0B 是真值）
- 网络：`network/wlp1s0/{download,upload,ipv4address,ipv6address,network}`
- 温度：`lmsensors/*-virtual-0/temp1`（gpu_top 27–29 ℃、cpu0 29 ℃、cluster0/1、wlan、q6_hvx 等 27 个 thermal zone 全部可读）
- 磁盘 I/O：`disk/{sda..sdf}/{read,write}`（sda=125.7 GB eMMC，`/sys/block/sda/stat` 换算，Idle 时 0 为真值）
- 电池：`power/battery_qcom_battery/charge` 恒为 0（驱动只暴露 capacity，无 energy_now/energy_full，UPower 里 energy=0 Wh、percentage=99%）

## 3. 本次改动

1. `~/.local/share/plasma-systemmonitor/overview.page`
   - GPU Face：`gpu/all/usage` → `lmsensors/gpu_top_thermal-virtual-0/temp1`，标题改为“GPU 温度”（饼图 0–100 ℃ 量程）。
   - Disks Face：`disk/(?!all).*/used` → `disk/sda/read` + `disk/sda/write`，文本卡显示实时读写速率（标题“磁盘 I/O”）。
   - 备份：`~/kde-backup-20261126/overview.page.bak`
2. 开机自启 ksystemstats（原来无 autostart、无 wants 链接，纯靠 D-Bus 激活，实测会缺席）：
   `~/.config/systemd/user/default.target.wants/plasma-ksystemstats.service → /usr/lib/systemd/user/plasma-ksystemstats.service`
   `systemctl --user is-enabled` 现为 `enabled`；同时修了 `~/.config/systemd/user` 目录被 root 占权的历史问题（`chown -R mrr:mrr`）。
3. 重启 `plasma-systemmonitor` 生效，红条消失，四个面板全部有真值（截图 `.scratch/sysmon3.png`）。

## 4. 仍然做不到的部分（硬限制，非配置问题）

- **GPU 占用率**：mainline msm 没有 `gpu_busy_percent`（`/sys/class/kgsl` 不存在，`find /sys -iname '*gpu*busy*'` 为空），debugfs 只有 ringbuffer/GMU 状态；ksystemstats 的 GPU 插件只有 Amd/Intel/Nvidia/Xe 后端（`ksystemstats_plugin_gpu.so`），无 Adreno/freedreno 后端，因此只注册一个裸 `gpu` 节点。要从内核侧拿到“占用率”目前没有可靠来源。
- 可拿到的 GPU 侧真值只有：`/sys/class/devfreq/3d00000.gpu/{cur_freq,trans_stat}`（当前 305 MHz，governor `simple_ondemand`）与 `gpu_top/bottom_thermal`。
- **per-core CPU 温度**：CPU 插件只匹配 x86 的 `coretemp`/`k10temp`（strings 可见），故 `cpu/*/temperature` 在本机不产数据；温度统一走 lmsensors（27 个 thermal zone 全部正常）。
- **磁盘占用率 / 根分区容量**：见第 1 节，Disk 插件不认 loop 设备。

## 5. 回滚

```bash
cp ~/kde-backup-20261126/overview.page.bak ~/.local/share/plasma-systemmonitor/overview.page
pkill plasma-systemmonitor
rm ~/.config/systemd/user/default.target.wants/plasma-ksystemstats.service
systemctl --user daemon-reload
```

## 6. 若确实需要 GPU 曲线

1. 自编 Adreno 后端插件：需 `base-devel` + `cmake` + Qt6/ECM 全套（约 1 GB），升级包后要随 ksystemstats 重编——与“改动要小”冲突；
2. 或写 10 行以内的取数脚本读 `devfreq/cur_freq` 与 `trans_stat` 的驻留时间做“活跃度”近似，作为独立小工具，不污染系统面板。
