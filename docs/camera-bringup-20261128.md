# 相机（CAMSS）bring-up 现状与计划 — 2026-11-28

> 结论先行：**不是"驱动没写"，而是驱动没编进内核、DTS 被 bringup 层关掉、接线参数抄错、外加 camss 对 interconnect 的硬依赖**。
> 当前进度：DTS 接线已按华为 W29_VA 厂商包改正并写入仓库；内核侧尚未编译/刷机验证。

## 1. 真机现状（2026-11-28 凌晨实测，SSH 到 192.168.1.123）

| 项 | 实测 |
| --- | --- |
| 板/SoC | `huawei,mrr-w29-va` / `qcom,sm8250`，内核 `7.2.0 #31` |
| `/dev/video*` | 只有 `video0/1`（`qcom_iris` 的 Venus 解码器），**没有相机节点** |
| `/dev/media*` | 无 |
| 设备树 | `soc@0/camss@ac6a000`、`cci@ac4f000`、`cci@ac50000` 三个节点**都存在但 `status = "disabled"`** |
| 驱动绑定 | `/sys/bus/platform/drivers` 下没有 camss / cci / csiphy 驱动 |
| 内核配置 | `CONFIG_VIDEO_QCOM_CAMSS=m`、`CONFIG_I2C_QCOM_CCI=m`，但 `/lib/modules/7.2.0…/kernel/drivers/media/platform/qcom/` 只有 `iris`/`venus`，**camss.ko / cci.ko 根本没装进系统** |
| 传感器驱动 | `ov13b10.c` 源码在树里，`CONFIG_VIDEO_OV13B10 is not set` |
| i2c 总线 | `/sys/class/i2c-adapter` 为空（CCI 没起，自然没有相机 i2c 总线） |

## 2. 内核侧支持度（源码核实）

- `drivers/media/platform/qcom/camss/camss.c:5757` 有 `{ .compatible = "qcom,sm8250-camss", .data = &sm8250_resources }`，SM8250 的 CSIPHY（3ph-1-0）、CSID 680、VFE 680 实现均在树内。
- `arch/arm64/boot/dts/qcom/sm8250.dtsi:4390/4431/4472` 已有 `cci0/cci1/camss` 节点，`ports { port@0..5 }` 六个 CSIPHY 出口。
- `drivers/clk/qcom/camcc-sm8250.c` 存在，`sm8250.dtsi` 引 `qcom,camcc-sm8250.h`。
- 结论：**相机子系统本身不需要移植**，主线已覆盖。

## 3. 为什么现在完全没相机（四个叠加原因）

1. **DTS 被最后一层关掉**：`dts/sm8250-huawei-mrr-w29-bringup.dts:20-21,63` 写了 `&camss/&cci0/&camera_wide_vana { status = "disabled" }`，而 `sm8250-huawei-mrr-w29-bringup.dts` 是整条 dts 链的**最后一层**（链：`gpu-audio-gravity-v10-radios → vibrator → gravity-v1 → capture-primary-speaker-v91 → capture-v71-pd → capture-v57 → adsp-mic → mic → gpu-audio → bringup`），last-write-wins。
2. **驱动没编译**：camss/cci 是 `=m` 且模块未安装；ov13b10 是 `not set`。
3. **接线圈参抄错**（详见 §4）。
4. **camss 硬依赖 interconnect**：`camss.c:5311 camss_icc_get()` 对 `devm_of_icc_get()` 失败直接返回错误，`camss_probe()` 在 5402 行据此失败；而本内核按既有约束关了 `CONFIG_INTERCONNECT_QCOM_SM8250`（`scripts/build_kernel.sh` 见到该符号 =y 会直接 die）。所以即使把 camss 编进去，也会 probe 失败 —— **必须打一个"icc 可选"补丁**。

## 4. 厂商真值（Huawei 开源包 `MRR-W29-W39_HarmonyOS4.0.0_opensource.tar.gz`）

提取路径：`kernel/arch/arm64/boot/dts/vendor/qcom/kona/MRR/W29_VA/huawei_camera.dtsi`
→ 内联 `kernel/arch/arm64/boot/dts/vendor/qcom/camera/kona-camera-sensor-mrr.dtsi`（副本已存 `docs/vendor/kona-camera-sensor-mrr.dtsi`）。

| 项 | 后摄（`qcom,cam-sensor0`） | 前摄（`qcom,cam-sensor1`） |
| --- | --- | --- |
| CSIPHY | **0** (`csiphy-sd-index = <0>`) | **2** |
| CCI | CCI0 master0 | CCI1 master0 |
| MCLK | MCLK0，GPIO **94**，**24 MHz** | MCLK2，GPIO **96**，24 MHz |
| RESET | GPIO **93** | GPIO **78** |
| AVDD 使能 | GPIO **26**（`CAM_REAR_AVDD`） | GPIO **26**（共用） |
| DVDD 开关 | GPIO **48**（`CAM_DVDD_SW`）+ GPIO **49**（`CAM_REAR_DVDD`） | GPIO **153**（`CAM_FRONT_VDIG`） |
| VIO | `pm8150a_l5` 1.8 V | 同 |
| 闪光灯 | `pm8150l_flash0/torch0/switch0` | — |
| 位置 | roll 90 / pitch 0 / yaw 180 | roll 270 / pitch 0 / yaw 0 |

厂商用 `qcom,cam-sensor` 由 EEPROM 识别型号，**没写具体 sensor part number**；后摄 13 MP 与 `ov13b10` 吻合（驱动已在树内），但仍需读 chip ID 确认。

## 5. 本次已改（仓库 DTS，未编译）

`dts/sm8250-huawei-mrr-w29-common.dtsi`：

1. `&camss` 的 endpoint 从 `port@1`（`csiphy1_ep`）改为 **`port@0`（`csiphy0_ep`）**，对齐厂商后摄 CSIPHY0；
2. 传感器 endpoint `data-lanes` 由 `<1 2 3 4>` 改为 **`<0 1 2 3>`**（原来与 csiphy 的 `<0 1 2 3>` 对不上）；
3. `clock-frequency` 由 19.2 MHz 改为 **24 MHz**（对齐厂商 `clock-rates = <24000000>`）；
4. `camera_wide_vana` 的使能 GPIO 由 31 改为 **26**（厂商 `CAM_REAR_AVDD`）。

尚未处理：DVDD 开关 GPIO48/49（主线无 gpio-hog 时靠默认电平，先测 chip ID 够用）、前摄整条链路（CSIPHY2/CCI1）、闪光灯。

## 6. 计划（v-cam1 测试内核）

1. 配置：`CONFIG_VIDEO_QCOM_CAMSS=y`、`CONFIG_I2C_QCOM_CCI=y`、`CONFIG_VIDEO_OV13B10=y`（内置，绕开"模块没装进系统"）。
2. 补丁：camss `icc` 可选（`-ENODEV/-ENOENT` 时 warn 并跳过；`icc_path` 为空时不设带宽）。
3. DTS：新增顶层 `dts/sm8250-huawei-mrr-w29-camss-v1.dts`，在 shipping 链之上重新 `okay` `camcc/camss/cci0/camera_wide_vana`。
4. 刷机只验证三件事：
   - `dmesg | grep -i camss` probe 成功；
   - CCI i2c 总线出现，`i2cdetect -y <bus>` 在 0x10 有应答；
   - OV13B10 chip ID（`0x300a/0x300b`）读得到 → 确认后摄型号。
5. 通过后再谈 RAW 采集（VFE RDI）与 softISP 预览（可复用 `out/research/dagu-mainline-linux` 的脚本）。

### 坑（先写在这）

- camss 首次上电涉及 6 路 CSIPHY/2 路 VFE 的 GDSC 与 camcc 时钟；GPIO/稳压没对齐时最坏表现是 probe 卡住或开机变慢，**保留旧内核与 HarmonyOS 菜单回退**。
- `CONFIG_INTERCONNECT_QCOM_SM8250` 仍保持禁用；icc 补丁只是让 camss 不因缺 provider 直接失败，带宽票不会生效（单路预览够用，多路会掉帧）。
- 后摄真实型号未证实：若 chip ID 不是 0x13b0，需要换 `hi846`/`s5kjn1` 等驱动再试。

## 7. 相关文件

- 厂商真值副本：`docs/vendor/kona-camera-sensor-mrr.dtsi`
- DTS：`dts/sm8250-huawei-mrr-w29-common.dtsi`（§582–632 相机段）、`dts/sm8250-huawei-mrr-w29-bringup.dts`（禁用层）
- 内核：`drivers/media/platform/qcom/camss/camss.c`（icc 依赖点 5311/5402）
- 参考项目：`out/research/dagu-mainline-linux`（同为 SM8250 的 MatePad，已有相机 PIX/SoftISP 全套记录）

## 8. v-cam1 构建结果（2026-11-28 00:05）

产物（`KBUILD_OUTPUT=/home/whyyds/matepad-linux-build`）：

| 文件 | 大小 | 说明 |
| --- | --- | --- |
| `arch/arm64/boot/Image` | 56,547,840 B | 含 camss/cci/ov13b10 内置 |
| `arch/arm64/boot/dts/qcom/sm8250-huawei-mrr-w29-camss-v1.dtb` | 135,424 B | 相机节点重新 `okay` 的板级 DTB |

配置落地（`/home/whyyds/matepad-linux-build/.config`）：`CONFIG_VIDEO_QCOM_CAMSS=y`、`CONFIG_I2C_QCOM_CCI=y`、`CONFIG_VIDEO_OV13B10=y`、`CONFIG_MEDIA_CONTROLLER=y`。

DTB 反编译核对：

- `camss@ac6a000`：`compatible = "qcom,sm8250-camss"`，**`status = "okay"`**；
- `camera@10`：`compatible = "ovti,ov13b10"`、`clock-frequency = 24000000`（`0x16e3600`）、`reset-gpios` 指向 GPIO 93；
- `cci@ac4f000`：`compatible = "qcom,sm8250-cci"`，已随顶层层重新启用。

内核侧补丁（已写入 `$KERNEL_SRC/drivers/media/platform/qcom/camss/camss.c`，标记 `MRR_OPTIONAL_ICC`）：

- `camss_icc_get()` 遇到 `-ENODEV / -ENOENT` 时把该 path 置 NULL 并继续，不再让 probe 失败；
- `camss_runtime_suspend/resume` 里两处 `icc_set_bw()` 前加 `if (!camss->icc_path[i]) continue;`。

**踩到的坑（重要）**：`scripts/build_kernel.sh` 在应用 `patches/q6afe-tdm-controls.patch` 时与共享内核检出里已有的 TDM 改动冲突而中止（与本相机改动无关）。本次改为手动链路：`apply-dts.sh` → `merge_config.sh`（mrr-w29.fragment + mrr-w29-stable-v2-camss.fragment）→ `olddefconfig` → `make Image qcom/…-camss-v1.dtb`。下次整套构建前要先处理这个音频补丁冲突，否则脚本仍然起不来。

**未做**：打包 recovery 镜像、刷机、真机 dmesg 验证（下一步）。
