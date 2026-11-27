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

## 9. v-cam1 首次真机启动（2026-11-28 01:10-01:25）

刷机：`out/arch-flash-camss-v1/`（只替换 FIT 的 kernel + fdt，ramdisk 沿用 mic4 基线），`fastboot flash recovery` + `flash recovery_vbmeta` + `fastboot reboot recovery`，均 OKAY。
**注意：刷完后平板 DHCP 换了地址，现在是 `192.168.1.223`（原 `.123` 已失效）**。

启动结果（`uname -r` 仍是 `7.2.0-g9814fb2a88ea-dirty`，但驱动已按新配置内置）：

```
[    0.211] platform ac6a000.camss: Adding to iommu group 11
[   11.790] i2c-qcom-cci ac4f000.cci: deferred probe timeout, ignoring dependency
[   11.790] i2c-qcom-cci ac4f000.cci: probe with driver i2c-qcom-cci failed with error -110
[   11.801] platform ac6a000.camss: deferred probe pending: qcom-camss: error finding src node
[   11.801] gcc-sm8250 100000.clock-controller: sync_state() pending due to ac6a000.camss
```

- 两个驱动都**已注册**：`/sys/bus/platform/drivers/i2c-qcom-cci`、`/sys/bus/platform/drivers/qcom-camss`；
- `camss` 进入 deferred（`error finding src node`），原因是它要等传感器端点上链，而传感器挂在 CCI 的 i2c 总线上，CCI 没起来就先挂住 —— 符合预期，不是新错误；
- 仍然**没有** `/dev/media*` / `/dev/video*`（相机）。
- 系统其它部分正常：桌面起来了、`/dev/input/event3` 触摸在、内存 7.5G 可用 4.8G；`systemctl --failed` 只有两条旧账（`mrr-backlight-perms.service`、`mrr-microphone-route.service`，与相机无关）。
- 附带发现：`mc: exports duplicate symbol __media_device_register (owned by kernel)` —— `CONFIG_MEDIA_CONTROLLER=y` 之后内核自带该符号，而系统里还装着一个外部 `mc` 模块，重复导出；暂未影响启动，但下次清理 modules 时要处理。

### 下一个卡点：CCI probe -110（ETIMEDOUT）

- DT 侧已核对：`cci@ac4f000` 有 `power-domains = <&camcc TITAN_TOP_GDSC>`、5 路 camcc 时钟（`camnoc_axi / slow_ahb_src / cpas_ahb / cci / cci_src`）、`cci0_default/sleep` pinctrl，节点 `status=okay`。
- `dmesg -l err` 里**没有**驱动自己的 `CCI reset timeout` / `master X queue Y timeout` 文案，说明超时发生在更外层（候选：genpd 上电等待、camcc 时钟 enable 后的寄存器访问、runtime PM resume）。
- 排查方向（下一轮）：
  1. 挂 debugfs 看 `pm_genpd_summary` 里 `TITAN_TOP_GDSC` 的驻留状态与 `clk_summary` 里 `cam_cc_cci_0*` 的 enable_count；
  2. 在 `i2c-qcom-cci.c` 的 `cci_reset/cci_run_queue/pm_runtime_resume` 加临时 `dev_info` 定位返回 -110 的具体点；
  3. 若确认是 genpd/时钟门控未开，则检查 `camcc` 与 `gcc` 的 sync_state 依赖（当前 `gcc-sm8250` 就因为 camss 未 probe 而 pending）。

## 10. 黑屏事故（v-cam2/v-cam3）——根因是 refgen 被降级成模块

**症状**：刷 v-cam2 后桌面全黑（无背光、无 `/sys/class/backlight`），`systemctl` 仍是 degraded（只有两条旧账），KDE 进程在但只挂在 `simple-framebuffer` 上。

**因果链（实测）**：
1. `/sys/class/drm/card0` 的 DRIVER 是 `simple-framebuffer` —— msm/dpu 没接管；
2. `/sys/kernel/debug/devices_deferred` 直接写原因：`ae94000.dsi / ae96000.dsi: msm_dsi: Failed to get supply 'refgen'`；
3. `88e7000.regulator`（`qcom,sm8250-refgen-regulator`）**没有驱动**绑定，regulator 列表里也没有 refgen；
4. 配置里 `CONFIG_REGULATOR_QCOM_REFGEN=m`（`REGMAP=y`），但 `/lib/modules/<ver>` 里没有任何 clk/regulator 模块 → refgen 永远不出现；
5. dmesg 早期 `DSI PLL(0) lock failed, status=0x00000000`（0.57s）——没有 refgen，DSI PHY 的 PLL 锁不上，面板不亮。

**验证**：手动编 `drivers/regulator` 模块 → `insmod qcom-refgen-regulator.ko` → 两条 DSI 立即从 deferred 列表消失（说明等待的就是它）；但 PHY 探测早在 0.57s 就失败过一次，`msm-mdss` 已经不重试，所以运行期装模块救不回来，必须让 refgen **在内核里、在 PHY 探测之前就就位**。

**教训**：`scripts/apply-dts.sh` + `merge_config.sh` 这条手动链会保留 KBUILD_OUTPUT 里漂移过的 `.config`，把 `REGULATOR_QCOM_REFGEN` 这类"开机必需"符号留在 `=m`。相机 fragment 已补 `CONFIG_REGULATOR_QCOM_REFGEN=y`（v-cam3 已编入 Image，`vmlinux` 里能 grep 到 `qcom-refgen-regulator`）。

**v-cam3 现状（未收尾）**：刷入后设备既不在 fastboot 也不在局域网，USB 无枚举 → 疑似早期 boot 挂死（待确认屏幕状态）。若确认挂死，回退包 `out/arch-flash-latest-mic4-arch-uuidfix` 可先恢复桌面，再单独排查 refgen 内置是否有 probe 卡死。

**相机进展（v-cam2 实测，已比 v-cam1 好）**：
- `camcc` 已绑定（`cam_cc-sm8250 ad00000.clock-controller`）；
- CCI 不再在 probe 阶段 -110，而是在 50.9s 报 `master 0 queue 0 timeout` —— 说明 CCI 控制器起来了，是**真正去读传感器**时超时（sensor 供电/复位/MCLK 时序或从机地址问题，下一步查 GPIO26/48/49 与 24MHz MCLK）。
- `camss` 仍 deferred：`qcom-camss: error finding src node`。

## 11. 黑屏真正根因（v-cam4 已修）+ 串口调试通道

**根因（两层，按实测顺序）**
1. `CONFIG_DRM_PANEL_AUO_OTM1901A` 在当前 config 里是 `not set` → 面板驱动压根没编进内核。`panel-auo-otm1901a.c` 没有 `MODULE_LICENSE()`，只能 `=y`（试图编成 `.ko` 会 modpost 报错，已验证）。
2. 此前还叠了 `CONFIG_REGULATOR_QCOM_REFGEN=m`（模块不存在）这一层。

**判定方法（设备上直接看）**：
- `/sys/bus/mipi-dsi/devices/ae94000.dsi.0/` 有 `waiting_for_supplier` 但没有 `driver` 符号链接 → 面板没绑上；
- `/sys/class/drm/card0/device/uevent` 的 `DRIVER=simple-framebuffer` → msm 没接管；
- `zcat /proc/config.gz | grep DRM_PANEL_AUO_OTM1901A` → `is not set`。

**v-cam4 结果（已刷，已验证绑定）**：`card0 DRIVER=msm_dpu`，`ae94000.dsi.0 -> panel-auo-otm1901a`。deferred 列表里 DSI 已消失，只剩 camss 和两条 geni_i2c。
**遗留**：`/sys/class/backlight/` 为空 —— RT8555 背光在 `i2c-11` 的 `11-0011` 上**没有驱动绑定**，亮度通道还是缺的。

**USB 串口调试通道（重要，替代网络）**：
- 平板 USB gadget serial 在 PC 上是 `COM27`（VID_0525:PID_A4A7，Linux g_serial），控制台是 `ttyGS0`；
- 波特率 115200 8N1；**root 账号 + 密码 `mrr`** 可登录（普通用户 `mrr` 在串口上会 Login incorrect）；
- 脚本：`.scratch\serial-root.ps1 -Cmd "..."`（自动登录 root 并执行命令、带回显）。
- 设备 Wi-Fi 现在在 `10.56.178.244/16`（热点网段），PC 在 `192.168.1.x`，互相不可达 → 串口是唯一通道。

## 12. 相机下一步（已定位，待下一次刷机一起做）

CCI 现在能起来（`ac4f000.cci -> i2c-qcom-cci`），`camcc` 也绑定，但 `dmesg` 在 ~50s 报 `i2c-qcom-cci: master 0 queue 0 timeout` —— 总线去读传感器无应答。

对照厂商真值，DT 只接了 3 个电源里的 2 个：
- ✅ AVDD：`camera_wide_vana`（GPIO26，1.8V 使能）
- ❌ DVDD：现在直接挂 PMIC `vreg_l3c_1p2`，但厂商是 **GPIO48（CAM_DVDD_SW）+ GPIO49（CAM_REAR_DVDD）两级开关**，再供到 sensor（厂商 `gpio-req-tbl` 里 `<&tlmm 48 0>`、`<&tlmm 49 0>`，active high）
- ✅ DOVDD：`pm8150a_l1` 1.8V（`regulator-always-on`）

→ 下一步给 DT 加两级 fixed regulator（48→49 串联，vin 取 `vreg_l3c_1p2`），sensor 的 `dvdd-supply` 指到第二级；这一步和背光 RT8555 驱动一起编进同一版内核再刷。

## §13 v-cam5 / v-cam6：黑屏回归修复 + 相机链路打通到 CCI

**v-cam5（已验证）**：把 `CONFIG_BACKLIGHT_KTZ8866=y` 加进 fragment，与 DVDD 两级开关一起编入。
开机实测：
- `/sys/class/backlight/ktz8866-backlight` 出现，max_brightness=2047，当前 1515；
- `11-0011` 绑定到 i2c 驱动 `ktz8866`；
- `card1 DRIVER=msm_dpu`，`ae94000.dsi.0 -> panel-auo-otm1901a`；
即亮度通道恢复，桌面/背光不再是黑屏。

**v-cam6（已验证到 /dev/media0）**：两个相机死结：
1. `drivers/media/i2c/ov13b10.c` 是 ACPI-only 驱动（只有 acpi_match_table，没有 of_match_table），
   CCI 建出来的 i2c client 名是 "camera"，永远不匹配 → 传感器 probe 根本没跑过。
   已在驱动里补 `ov13b10_of_match`（`ovti,ov13b10`）。
2. `camss@ac6a000` 的 `interconnects` 在本板（无 SM8250 ICC provider，驱动必须禁用）上
   `devm_of_icc_get()` 返回 -EPROBE_DEFER，camss 永远 deferred（"error finding src node" 出自
   `drivers/interconnect/core.c:525`）。已在 camss-v1 顶层 DTS 的 `&camss` 里
   `/delete-property/ interconnects; /delete-property/ interconnect-names;`。
开机实测：`devices_deferred` 里 camss 消失，`/dev/media0`、`/dev/video*` 出现，
`20-0010`（OV13B10）开始 probe，报 `failed to find sensor: -5`。

**CCI 仍超时（未解）**：`i2c-qcom-cci ac4f000.cci: master 0 queue 0/1 timeout`，
即 `cci_run_queue` 等 IRQ 超时（不是 NACK），读/写都一样。已排除：
- CCI 引脚：官方 DTB 与 sm8250.dtsi 都是 gpio101/102 + bias-pull-up，实测 pads `func1 pull up` 正常；
- runtime PM：`power/control=on` 强制 active 后依然超时；
- CCI 复位：probe 与 unbind/bind 后立即访问仍超时（复位链路本身能收到 IRQ）。

**DVDD 接线纠错（v-cam7）**：从设备里 dump 出来的官方 `out/_tmp/MRR-W29.DTB` 反编译可见：
`camera@10` 的 `dvdd-supply` 指向 `vreg_l3c_1p2`（PMIC LDO3），不是 GPIO48/49 两级开关；
而且官方 DT 里 **gpio48/49 是 QUP16 的 I2C/SPI 引脚**（`qup-i2c16` / `qup-spi16-data-clk` 状态）。
也就是说 v-cam5 按厂商 msm-4.19 dtsi 加的 `camera_dvdd_sw(48)->camera_rear_dvdd(49)` 会和 QUP16 抢引脚，
DVDD 反而可能根本没上电（实测 gpio48/49 是 `func1`，不是 gpio 输出）。
v-cam7 已改回 `dvdd-supply = <&vreg_l3c_1p2>` 并删掉两个 fixed regulator；
同时在 `ov13b10_power_on()` 里加了一行打印（MCLK 频率、reset 电平、dovdd/avdd/dvdd 是否 enable），
下次开机直接看电到底通没通。

**调试通道**：重启后串口 getty 若挂掉（表现为能回显但命令不执行），可先用
`ssh -i ~/.ssh/id_ed25519_mrr root@<ip>` 进去 `systemctl restart serial-getty@ttyGS0` 救回来；
平板现在的 mDNS 名是 `mrr-w29.local`（会换 IP，别写死）。
