# MRR-W29 重力传感器 gravity-v3

## v2 设备检测结论

gravity-v2 刷入并重启后确认：

- `hexagonrpcd` 成功启动并完成 `INIT_ATTACH_SNS`；
- SEE service 400 可发现，QRTR 通信正常；
- 但 SLPI 在约 2.27 秒发生 fatal crash 后恢复；
- 日志明确报缺少 `sns_reg_version` 和 `/odm/etc/sensors/config`；
- 因此只返回类型名，没有 `accel suid` 或样本；
- 声卡、PCM、扬声器和麦克风仍正常注册。

完整日志：`logs/gravity-v2-device-check.txt`。

## v3 修复内容

从原厂 `super.img` 的 EROFS 分区只读提取：

- vendor sensors config：57 个 JSON；
- odm sensors config：17 个 JSON，包括 `bmi160_0.json`；
- BMI160 配置确认 `soc_id=356`，`hw_platform` 允许 `MTP/QRD`。

gravity-v3 将这些文件放入 HexagonFS 的 `sensors/config/`，补充：

```text
sensors/sns_reg_version = version=4\0
socinfo/soc_id          = 356
socinfo/hw_platform     = MTP
```

ODM 配置文件名与 vendor 配置目录合并，因为当前 `hexagonrpcd` 的固定
协议树只暴露 `/vendor/etc/sensors/config`。原始 registry 和音频配置没有
修改；只有配置路径服务位置按该映射规则统一。

## 音频保护校验

v3 的 Image 和 DTB 与 v1/v102 完全一致：

- Image：`5833e224f86eccd9108be67576a7c514cc996bd697b2a2f476e34710389fd818`
- DTB：`ffafbb032c06ae1753f172c6b27f0da3e27157af06680fead8521048d521dc3d`

没有修改 TDM、SmartPA、WCD、q6routing 或麦克风路径。

## 产物与验证

目录：`out/gravity-v3/`。刷写脚本默认 dry-run：
`scripts/flash-gravity-v3.ps1`。

刷入并重启后，重点采集：

```sh
cat /run/mrr-ssc-gravity.log
cat /run/mrr-ssc-hexagonrpcd.log
dmesg | grep -iE 'slpi|fastrpc|sensor_pd|DOG|mrr-ssc'
```

成功标准：日志出现 `accel suid`、`accel 25 Hz`、`accel sample`，并且
对应 `/dev/input/event*` 有非零事件流。v2 和 v1 均保留，可随时回滚。
