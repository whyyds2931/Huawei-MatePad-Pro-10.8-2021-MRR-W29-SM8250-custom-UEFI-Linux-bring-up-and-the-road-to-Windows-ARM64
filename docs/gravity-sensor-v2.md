# MRR-W29 重力传感器 gravity-v2

## 当前结果

gravity-v2 已在主机侧完成打包，**尚未刷机**。它从 gravity-v1 继承
`Image` 和 DTB，不重新编译或修改音频路径；两者 SHA-256 完全一致：

- Image：`5833e224f86eccd9108be67576a7c514cc996bd697b2a2f476e34710389fd818`
- DTB：`ffafbb032c06ae1753f172c6b27f0da3e27157af06680fead8521048d521dc3d`

v102 音频、四颗 SmartPA、麦克风和 TDM 配置因此保持不变。v1 目录
`out/gravity-v1/` 未覆盖，可作为回滚版本。

## 本轮修复

之前的 gravity-v1 只有 QRTR SEE 客户端，没有为 SLPI 提供 FastRPC
反向文件通道，所以 SEE 只能列出 `accel/gravity/gyro/ambient_light` 类型，
不能得到 SUID。v2 新增：

1. 0001–0008 补丁构建的 `hexagonrpcd`，以 AArch64 静态 ELF 形式放入
   initramfs，避免 initramfs 的 musl 与 glibc 动态加载器不匹配；
2. 原厂 `tmp/stock-vendor-sensor/sns_reg_config`；
3. `tmp/stock-persist-sensor/` 中的 W29 registry 文件；
4. `hexagonrpcd -f /dev/fastrpc-sdsp -s` 先启动，随后才启动
   `mrr-ssc-gravity`。客户端不再二次 `INIT_ATTACH_SNS`。

当前没有把缺失的 Android `sensors/config/*.json` 人工伪造进镜像；因此
如果 v2 仍只有类型名而没有 `accel suid`，下一步应核对原厂 config 的
提取或 `hw_platform` token，而不是改音频或 AP I2C。

## 产物

目录：`out/gravity-v2/`

- `recovery-gravity-v2.img`
- `recovery_vbmeta-gravity-v2-unlocked.img`
- `initramfs-gravity-v2.img`
- `Image-mrr-w29`
- `sm8250-huawei-mrr-w29-gpu-audio-gravity-v1.dtb`
- `SHA256SUMS`

构建脚本：`scripts/build-gravity-v2.sh`。刷写脚本默认只做 dry-run：
`scripts/flash-gravity-v2.ps1`，只有显式加 `-ConfirmFlash` 才会写入。

## 设备端验收

刷入并人工重启后，先采集：

```sh
cat /run/mrr-ssc-start.txt
cat /run/mrr-ssc-gravity.log
cat /run/mrr-ssc-hexagonrpcd.log
dmesg | grep -iE 'slpi|fastrpc|sensor_pd|DOG|uinput|mrr-ssc'
ls -l /dev/input/event* /dev/uinput
```

成功标准是日志中同时出现 `accel suid`（或 `gravity suid`）、`accel 25 Hz`
以及 `accel sample`/`gravity sample`；再观察对应 `/dev/input/event*` 在
1 秒内产生非零字节。只有“uinput 设备创建成功”不算传感器已恢复。

回滚时使用 `out/gravity-v1/` 的 recovery/vbmeta，或回到已验证的 v102
启动文件；v2 不会改写这些目录。
