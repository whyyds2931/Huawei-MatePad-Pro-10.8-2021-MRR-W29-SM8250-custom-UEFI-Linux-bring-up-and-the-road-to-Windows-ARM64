# MRR-W29 gravity-v1 记录

日期：2026-11-18

## 实现

gravity-v1 在 v102 已验证的 Primary-TDM/四 SmartPA/WCD 麦克风树上只增加两层：

1. `sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dts` 在 SLPI `glink-edge` 下
   增加原厂同样的 `IPCRTR` child，并保留 `qcom,msm-ssc-sensors` 兼容节点。
2. `mrr-ssc-gravity` 通过 AF_QIPCRTR 访问 SSC QMI service 400，查询 `gravity`
   SUID；没有 gravity 实例时回退到 `accel`。第一组三轴值以
   `INPUT_PROP_ACCELEROMETER` uinput 设备 `mrr-ssc-gravity` 暴露。

物理器件仍由 SLPI SEE 管理；当前证据最强的 registry owner 是 `sns_bmi160`，
没有新增 AP 侧 BMI160 I²C 节点。

## 构建结果

独立输出目录：`out/gravity-v1/`

- `Image-mrr-w29`
- `sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb`
- `initramfs-gravity-v1.img`
- `recovery-gravity-v1.img`
- `recovery_vbmeta-gravity-v1-unlocked.img`

配置已确认：`CONFIG_QRTR=y`、`CONFIG_QRTR_SMD=y`、`CONFIG_INPUT_UINPUT=y`、
`CONFIG_QCOM_APR=y`。DTB 已确认含 `IPCRTR`、`qcom,msm-ssc-sensors`、
`Primary TDM0 Playback` 和四路 WCD TX 路由。

v102 文件没有被覆盖，也没有刷机或重启。v102 回滚仍使用原来的
`out/v102-speaker-fixed/recovery-v102-speaker-fixed.img` 和对应 vbmeta。

## 设备端验证（人工确认后）

刷入 gravity-v1 后，先等待 SLPI 运行，再采集：

```sh
cat /run/mrr-ssc-start.txt
cat /run/mrr-ssc-gravity.log
dmesg | grep -Ei 'slpi|glink|IPCRTR|qrtr|qmi|ssc|sensor|uinput'
cat /proc/bus/input/devices
```

成功标准：看到 QRTR service 400、gravity 或 accel SUID、至少一个 XYZ sample，
并在 input 列表中出现 `mrr-ssc-gravity`；随后分别回归麦克风采集和 v102 扬声器
播放。失败时不修改音频参数，直接刷回 v102 recovery/vbmeta。

## 2026-11-18 设备结果

已刷入并重启验证。当前已证实：

- SLPI remoteproc 正常启动；
- `/dev/fastrpc-sdsp` 已创建，`INIT_ATTACH_SNS` 返回成功；
- QRTR 发现 SSC service `0x190`（400）；
- `mrr-ssc-gravity` uinput 设备已注册；
- 音频声卡、PCM capture/playback 节点仍全部存在。

当前阻塞：`sns_suid` 对 `accel`/`gravity` 只返回 data type，没有返回实例 SUID，
因此尚未收到 XYZ sample。说明 Linux 传输和 FastRPC 链路已打通，但 SLPI 上的
传感器实例/registry 尚未被原厂 `sensors.qti` 初始化；不能把 uinput 节点出现
误报为重力数据已经可用。设备日志保存在 `logs/gravity-v1-device-check-r4.txt`
和 `logs/gravity-v1-device-check-r5.txt`。
