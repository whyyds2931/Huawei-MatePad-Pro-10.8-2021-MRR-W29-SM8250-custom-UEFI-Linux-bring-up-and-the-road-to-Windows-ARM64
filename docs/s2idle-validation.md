# MRR-W29 整机待机验证（2026-11-25）

基线：已刷入并验证的 `dual-sync6-primary-audio1-sleepfix1`，保留音频立体声/S16_LE、
双路背光、120秒息屏、锁屏及电源键切换显示。本文后续于 `display-sleepfix1-result.md`，
不修改其当时“系统待机未启用”的历史结论。

## 能力与测试方法

运行内核 `/sys/power/state = freeze mem disk`，`mem_sleep = [s2idle]`。
没有可选择的 `deep` 模式；这不等于只能关屏，s2idle仍会冻结程序并暂停设备。
CPU最终进入多深的低功耗状态、实际节电幅度，需要额外测量，不能由模式名字推断。

PMIC RTC的唤醒开关enabled，`rtcwake -m on -s 3`测试成功，RTC alarm IRQ计数递增。
先锁屏、关闭显示并验证actual_brightness=0，再执行短时RTC定时待机。
使用 CLOCK_BOOTTIME 增量减 CLOCK_MONOTONIC 增量计算实际暂停时间，检查
suspend_stats、boot ID、显示、音频。USB gadget串口在待机后重新连接，getty会
重新要求登录；不能将旧shell失效当成整机挂起。日志写入设备/var/log避免丢失。

## 结果

运行boot ID始终为 `208c51ad-9684-43f7-bab1-f3e909e5063b`。

| 测试 | 实际暂停秒数 | 结果 |
|---|---:|---|
| 首次RTC 10秒 | 10.645 | 成功，恢复后显示/音频正常 |
| RTC 5秒 | 5.758 | 成功，显示和音频回归通过 |
| RTC 10秒 | 10.852 | 同上 |
| RTC 20秒 | 20.788 | 同上 |
| 实体键测试，60秒兜底 | 60.733 | 正好到定时，不能据此确认按键唤醒 |
| 实体键测试，120秒兜底 | 33.777 | 提前恢复，用户确认按键几秒内点亮、锁屏触控正常 |

前六次内核统计success=6、fail=0，没有更换内核或引入旧音频模块。
电源键wakeup_sources条目计数始终为0，不能仅凭该计数判定按键不起作用；本轮
按键验证依据早于RTC的恢复时间和用户同步操作反馈。测试后关闭剩余RTC闹钟。

源码检查：当前GT7382触控驱动仍使用20ms轮询，没有IRQ手势唤醒路径。
因此普通息屏可双击唤醒，但**进入s2idle后双击不能作为唤醒手段**。
这一轮只验证电源键和RTC唤醒，没有声称完成触摸低功耗手势驱动。

## 系统接入

新增 `config/systemd/90-mrr-s2idle.conf` 与 `scripts/install-mrr-s2idle.sh`：

- 解除sleep.target、suspend.target的旧mask，明确选择mem/s2idle。
- 只允许Suspend，继续禁止hibernate、hybrid-sleep、suspend-then-hibernate。
- 各PowerDevil档位显式设置AutoSuspendAction=0，避免旧的timeout=0歧义。
- 保持电源键PowerButtonAction=128、自动息屏120秒及锁屏配置。
- 只开放用户主动选择的整机睡眠，不自动把普通息屏升级为整机待机。
- logind `CanSuspend`返回yes。

安装前配置和mask软链接保存到设备
`/var/lib/mrr-baselines/pre-s2idle.YwyVP0/`。回滚方法：重新mask
sleep.target/suspend.target，移除新sleep.conf.d文件，按需要恢复该目录的
powerdevilrc，再重启用户powerdevil服务；不需要刷机。

测试脚本 `scripts/verify-mrr-suspend.py` 不改系统策略，可在设备root下后台运行，
默认测试5/10/20秒。适用于已确认RTC唤醒可用的本机，不是任意设备通用测试器。

日志：`logs/suspend-initial-capabilities.txt`、`suspend-rtc-alarm-test.txt`、
`suspend-test1-result.txt`、`suspend-first-resume-health.txt`、
`suspend-regression-and-policy.txt`、`suspend-powerkey-result.txt`、
`suspend-powerkey2-result.txt`、`suspend-systemd-install-launch.txt`。

每次进入待机时有一条ADSP固件缓存路径的ENOENT消息，现有测试均能恢复且音频
正常，尚未证实为实际功能故障。未测长时间离线耗电、整夜待机或所有外设组合，
不能声称所有历史偶发挂起已彻底排除。

## 标准systemd流程

安装策略后用RTC预设15秒唤醒，再执行`systemctl suspend`，没有自行写/sys/power/state，
也没有在测试脚本中手动关屏来替代系统流程。systemd-suspend.service日志明确记录
user.slice冻结、Executing suspend、返回与解冻，服务成功退出。
CLOCK_BOOTTIME差值测得实际暂停13.866秒，内核累计success=7、fail=0。
桌面和背光同步服务active，显示恢复On、bl_power=0；logind CanSuspend=yes。
见`logs/suspend-systemd-result.txt`。

恢复后再播放测试音返回0。最终策略：三个档位AutoSuspendAction=0、电源键128、
息屏120秒、LockBeforeTurnOffDisplay=true，kscreenlockerrc仍保持自动锁屏及
LockOnResume=true。只解除sleep/suspend的mask，其余三个休眠类型继续mask。
最终配置归档`out/baselines/s2idle-manual/rootfs-config.tgz`，另有设备端
`/var/lib/mrr-baselines/s2idle-manual/`。tar归档不表达mask删除，恢复时还需按
安装脚本明确unmask sleep.target/suspend.target。
归档SHA256：`be0960c844c966fbf4badba6708eb459c99517fabca145ba673023be16c6b504`。
音频与策略最终读回见`logs/suspend-final-regression-snapshot.txt`。
