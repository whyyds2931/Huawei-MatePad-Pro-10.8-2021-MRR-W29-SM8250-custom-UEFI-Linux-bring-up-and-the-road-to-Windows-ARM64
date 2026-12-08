# MRR-W29 重力传感器审计（2026-11-18）

## 结论

当前 v102 内核启动后没有注册重力传感器：`/sys/bus/iio/devices` 为空，
`/dev/iio*` 不存在，`/proc/bus/input/devices` 只有电源键、Hall、耳机等输入，
dmesg 没有加速度计/陀螺仪探测记录。音频 v102 未修改。

这不是单纯的用户态 gravity 服务故障。当前缺少的是 Qualcomm SLPI/SSC 传感器
出口（或一个已知物理 I²C/SPI IMU 的完整驱动链）。

## 已证实

1. 设备端 `remoteproc0` 名为 `slpi` 且状态为 `running`，固件
   `qcom/sm8250/huawei/mrr-w29/slpi.mdt` 已启动；因此不能把问题归结为 SLPI
   未启动。
2. 当前板级 DTS 只覆盖 SLPI 固件名（[sm8250-huawei-mrr-w29-common.dtsi](../dts/sm8250-huawei-mrr-w29-common.dtsi:1111)），没有
   `qcom,msm-ssc-sensors` 节点，也没有 BMI/LIS/LSM/MPU 等硬件节点。
3. Huawei 原厂 Kona 基础 DTS 明确声明：
   `qcom,msm-ssc-sensors { compatible = "qcom,msm-ssc-sensors"; qcom,firmware-name = "slpi"; }`。
   原厂 MRR `huawei-sensor.dtsi` 本身只配置 Hall GPIO，不声明一个 AP 侧 I²C/SPI
   加速度计。
4. 原厂 MRR `huawei_dev_detect.dtsi` 将 `g_sensor = <0>`、`gyroscope = <0>`、
   `compass = <0>`、`l_sensor = <0>`、`airpress = <0>` 设置为 `NO_DETECT`。
   这不是足够的“硬件不存在”证明，但说明原厂板级树没有启用这些 AP 侧设备检测。
5. 当前内核配置中 `CONFIG_QCOM_SSC_BLOCK_BUS` 未启用；该驱动匹配的是
   `qcom,ssc-block-bus`，不是原厂 `qcom,msm-ssc-sensors` 节点，不能直接当作
   SM8250 SLPI 重力驱动。
6. 原厂 `drivers/sensors/sensors_ssc.c`（`CONFIG_SENSORS_SSC=y`）只是创建
   `/dev/sensors`、提供慢时钟 ioctl 和 SLPI boot/SSR sysfs；它不实现加速度数据
   读取或 IIO/input 注册。因此仅移植该文件不会修好重力传感器。

## 当前阻塞点

- 传感器真实型号、地址、IRQ、供电和方向矩阵尚未在可用 DTS/DTBO 中得到证实；
  不能安全地套用 `st_lsm6dsx` 或 `bmi160`。
- 现代内核树没有 Qualcomm SSC sensor client/HAL。即使补回原厂
  `qcom,msm-ssc-sensors` 节点，也只会得到一个当前无人绑定的 DT 节点。
- 设备端是 Linux 用户空间，不包含 HarmonyOS 的专有 sensors HAL；SLPI 正常运行
  不等于 Linux 已经拥有 gravity 设备。

## 最小可行修复路径（尚未实施）

1. 先确认目标：若只要求原厂 Android/HarmonyOS 传感器，需要恢复对应 vendor
   sensor HAL/SSC 客户端；若要求 Linux，需要实现一个 SSC→IIO/input 客户端，或
   确认物理 IMU 后启用匹配的 IIO 驱动。
2. 在不改变音频的独立实验版本中补入原厂 `qcom,msm-ssc-sensors` 节点，验证
   是否出现任何 SSC 服务/设备；这一步本身不能宣称修复。
3. 只有在获得 SSC 服务协议或硬件型号后，才制作驱动和用户态测试补丁。

本轮未修改 DTS、Kconfig、内核源码、镜像或设备分区，也未刷机；v89/v102 音频
回滚基线保持不变。
