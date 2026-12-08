# 息屏、背光与唤醒修复（2026-11-25）

基线：`out/arch-flash-dual-sync6-primary-audio1/`，音频已由用户确认声音大小正常。
音频 rootfs 配置归档：`out/baselines/audio-stereo-20261125/rootfs-config.tgz`，
SHA256 `1fdcc3718f06b254324be3a00cb0e852697f912df867554fd79b725d85f88387`。
对应详细配置与验证见 `audio-dual-sync6-primary-result.md`。

## 本轮发现

1. RT8555 双路驱动明确拒绝零亮度，`bl_power=4` 经 `backlight_get_brightness()`
   得到0后返回 `-ERANGE`，并强制改回 power on。显示进入DPMS Off也无法关闭背光。
2. 实机仍在运行旧版 `/usr/local/bin/mrr-backlight-bridge.py`：只写I2C-11一颗
   芯片，以非线性映射直接改0x04/05；它绕过配对驱动，导致设置410、实际205，
   也会破坏息屏。停止该进程后双路410读回正确。
3. Plasma 6.8.3使用 `powerdevilrc`，三个电源档均为 `PowerButtonAction=0`。
   老 `powermanagementprofilesrc` 中的 action=6 既未装机，也不是当前枚举值。
   当前 `ToggleScreenOnOff=128`、`TurnOffScreen=64`。
4. 原配置 timeout=0 并不等于禁止自动息屏。PowerDevil会把0夹到最短约60秒，
   必须使用 `TurnOffDisplayWhenIdle` 控制开关。
5. 系统 sleep/suspend target 在本轮开始前就被mask，只有s2idle支持；触摸驱动
   仍是轮询实现。因此本轮处理的是显示DPMS/背光/桌面唤醒，**没有启用或验证
   整机S2idle、深度休眠、休眠到磁盘**。
6. 原锁屏配置为 `Autolock=false`、`LockOnResume=false`，不是本轮新关闭。

## 修复内容

- `drivers/mrr-rt8555/mrr_rt8555.c`：允许0亮度与blank，避免0向下取整导致下溢；
  同时写两颗RT8555并读回校验。blank保留正常亮度请求，恢复时还原；错误恢复
  上一次power状态，而非强制点亮。保留电源/偏压，不切换GPIO或修改电流电压。
- `scripts/mrr-display-backlight.py`：root服务每100ms跟随唯一DSI输出的DPMS，
  Off对应bl_power=4，On对应0；只管理背光电源，亮度由PowerDevil原生控制。
  缺少设备时等待，不绕过内核直接写I2C。
- 停止旧亮度脚本并将其autostart的Hidden设为true；源码旧桥也在检测到配对驱动
  时退出，防止未来误装后与新驱动争用。
- 电源键动作128；AC/Battery/LowBattery均启用120秒自动息屏。
- 用户指出锁屏关闭后，恢复 `Autolock=true`、`Timeout=2`、`LockOnResume=true`，
  各电源档 `LockBeforeTurnOffDisplay=true`。

## 已验证与首次重启发现的回归

- 模块在原内核上热替换成功，vermagic完全一致，未改整个内核。
- 亮度410 → bl_power4时actual=0 → bl_power0时actual=410；brightness=0也通过。
- 原生PowerDevil电源键事件能息屏/恢复，六轮软件注入测试交替使用双击与电源键，
  全部验证DPMS Off/On及实际亮度0/410。
- 用户实体测试确认“背光全灭，双击和电源键均能唤醒”。
- 60秒自动息屏测试记录59.6秒，actual=0；之后设为日常120秒。
- 已刷写sleepfix1 recovery/recovery_vbmeta，两个写入与reboot recovery均OKAY。
- 首次重启后用户反馈背光又没关。检查发现新服务的
  `After=mrr-peripherals.service` 与原服务 `After=multi-user.target` 及新服务的
  WantedBy形成循环，systemd明确删除了新服务启动任务。此时DPMS Off但
  bl_power0、actual419。手动启动后变成Off/4/0，用户确认“现在行了”。
- 已删除错误After依赖，worker本身等待sysfs即可；`systemd-analyze verify`
  通过。修正保存在设备和源码及rootfs-payload中。需以修正后的rootfs安装脚本为准。

六轮测试只能证明该范围内未复现黑屏；不能据此声称所有历史偶发“睡死”根因
均已确认。当前内核面板disable仍是no-DCS，enable会发sleep-out/display-on。
WSL源码中的另一版面板disable已有改动但不在运行Image里，本轮未混入它。

## 产物与恢复

目录：`out/arch-flash-dual-sync6-primary-audio1-sleepfix1/`。

- Recovery SHA256：`56157152ef4ec28cc6096c91e7f186317fa4645907c25577af32876cf8f2fb94`
- RT8555模块：`d8166ac795bc08d336f58a8881769410b2666ab1072b9c2c302384913eba2988`
- Image仍为`a683b7457ae752ac424bcac947384daed1bfd6a8bc4b97297cdc9d4498e47230`
- DTB仍为`d7da66c0232f4711db3ffb224f55bf919f6aebd77e8b01af1c59d1fdb767c29f`

`scripts/package-display-sleepfix1.sh`校验基线哈希，断言initramfs成员只改变
`lib/modules/mrr_rt8555.ko`。首32MiB启动链、内核、音频DT不变。
`scripts/flash-display-sleepfix1.ps1`校验候选/回滚hash及设备序列号，只刷两个
recovery分区，用`fastboot reboot recovery`进入Linux。

Rootfs安装：将包内 `rootfs-payload/` 传到设备，以root执行其中
`install-mrr-display-sleepfix.sh PAYLOAD_DIR mrr`。音频仍需保留其两份配置。
模块由WSL `/home/whyyds/matepad-linux-build-gravity-v1`缓存构建，没有清缓存。

原始rootfs备份：设备`/var/lib/mrr-baselines/pre-sleepfix1/`。
恢复旧模块前应先停止/禁用`mrr-display-backlight.service`，然后刷回audio1包，
恢复所需旧配置；旧版不支持关背光，不能把回滚当作息屏已修复。

日志：`sleep-module-live-test.txt`、`sleep-display-policy-test.txt`、
`sleep-powerkey-injection.txt`、`sleep-wake-regression.txt`、
`sleep-idle-test-result.txt`、`flash-display-sleepfix1.txt`、
`sleep-postboot-service-cause.txt`、`sleep-service-ordering-fix.txt`、
`sleep-lock-restored.txt`（均位于logs/）。

## 修正后第二次重启结果

使用`reboot recovery`回到Linux，boot ID
`208c51ad-9684-43f7-bab1-f3e909e5063b`。背光服务自动active、SDDM active，
启动日志没有ordering cycle，blank support v1模块自动加载，音频仍为
MatePad Speakers + S16_LE/48k/4ch，见`logs/sleep-final-reboot-health.txt`。

最终锁屏测试（`logs/sleep-final-lock-test.txt`）：

- 电源键：DPMS Off、actual=0、ScreenSaver GetActive=true。
- 双击：DPMS On、actual=419、GetActive仍为true，即唤醒后保持锁屏。
- 没有通过工具绕过或解除锁屏。

重启后播放系统语音样本返回0，PCM为S16_LE/48k/4ch且RUNNING，结束6秒后
closed，见`logs/sleep-final-audio-and-snapshot.txt`。最终音频、背光服务、模块、
锁屏与电源策略已归档到`out/baselines/sleepfix1-final/rootfs-config.tgz`，
SHA256 `586580ae48ba5de82761916bb28b8088170a4a28a031ee77309c9140a205d6aa`；
设备上同份位于`/var/lib/mrr-baselines/sleepfix1-final/`。
