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
## §14 相机包把 f2fs 修复覆盖回旧版：根因与 v10 修复（2026-11-28）

### 14.1 为什么"修过的坑"又出现

v-cam1~v9 的打包脚本一律沿用 mic4 时代基线：

```
BASE  = out/mic4-smp2p13                          # recovery
RAMDSK= out/arch-flash-latest-mic4-arch-uuidfix/_work/initramfs-final.img
```

这个 ramdisk 里的 `f2fs_mrr_userdata.ko` 是 **r8 之前**的版本（5,442,864 B，含字符串
`MRR append reject`）；而 arch-v4（11-20）那版 ramdisk（`out/arch-v4/initramfs-arch-v4.img`，
sha256 前缀 `371698a5…`）里是 **r8**（5,442,432 B，含 `relying on roll-forward`）。
于是每刷一次相机包，就把 arch-v4 §10.3 修好的判定条件整块覆盖回旧版。

老版判定：`(flags & CP_UMOUNT_FLAG) || append > 0` 才放行。硬断电后 CP 是
`flags=0x1044`（无 UMOUNT）且 `append=0`，两条都不满足 → 直接 `-117 (EUCLEAN)`。
r8 删掉了 clean-umount 前置条件，交给 f2fs 自身 roll-forward。设备日志打
`MRR append reject` 就是老版铁证。

### 14.2 打包规则（写死，别再违反）

1. **ramdisk 只从"当前已验证最新版"起底**，不从任何历史包（mic4/v90/…）整块复用；
2. 任何 `.ko` 进 ramdisk 前必须 `modinfo -F vermagic` 等于目标内核 `uname -r`，否则不许打；
3. 靠串口/临时推送救回来的模块（`f2fs_mrr_userdata` r8、`f2fs_mrr_ro`、`overlay`）
   **必须回写进 ramdisk**，不允许只活在 RAM 里；
4. 内核/DTB 若走增量编译，ramdisk 的模块集合必须单独核对版本，二者互不覆盖。

### 14.3 v10 包内容（`out/arch-flash-camss-v10/`，已打包，未刷）

| 部件 | 取值 |
|---|---|
| kernel / DTB | v8 相机版（`7.2.0-g9814fb2a88ea-dirty`，DTB `5cf96065…`） |
| ramdisk 基底 | v9 最新脚本（uuidfix `92975890…`、arch-v6 取消 gate、新 backlight） |
| f2fs 写模块 | **r8** `5,442,432 B`（`relying on roll-forward`） |
| 只读/overlay | `f2fs_mrr_ro.ko` / `overlay.ko` 均为 9814 重建版（vermagic 已核） |
| 救援工具 | `fsck.f2fs 1.16` + `libf2fs.so.10` + `/bin/mrr-fsck-userdata` |
| 自检 | `/bin/mrr-selfcheck`，`/init` 在 Arch 分支前执行，结果写 `/run/selfcheck.txt` 并打 console |
| 清理 | 删掉 `CONFIG_QUOTA=y` 下无效的 `quota_tree/quota_v2.ko` 及其 insmod 行 |

校验：

```
recovery-camss-v10.img                  sha256 18f96e741ebdbf6d…b7df  100663296 B
recovery_vbmeta-camss-v10-unlocked.img  sha256 fa71290ab285fb16…0d58  1048576 B
initramfs (/tmp/v10-initramfs.img)      sha256 148af5c88ebdb02c…dfd5
FIT 内 /images/ramdisk/hash-1           = 148af5c8…（与文件一致）
条目 960（v9 472 → +fsck/lib +selfcheck，删 2 个 quota ko）
```

### 14.4 刷入后首启应看到

`/run/selfcheck.txt` 里四个模块 `ok` + `fsck.f2fs present`，`selfcheck: rc=0`；
`mrr_f2fs_userdata` 挂载日志应是 `relying on roll-forward` 而不是 `MRR append reject`。

## 15. v10 首刷失败与 v11（f2fs 写模块按当前内核重编）

### 15.1 现象
- v10 已刷入（`recovery-camss-v10.img` sha256 `18f96e74…`），首次开机 `selfcheck: rc=0`，四个模块 vermagic 全部 `7.2.0-g9814fb2a88ea-dirty`，`fsck.f2fs` 在位。
- 但 `/run/arch-start.log` 报：`mount: mounting /dev/sda41 on /run/android-data-rw failed: No such device`；`/run/arch-failure.txt` 为 `userdata read-write mount failed`，Arch 未启动，停在诊断 shell。

### 15.2 定位（不是 append 标志问题）
- `No such device` = ENODEV。查本树 `fs/namespace.c:3808`，`do_new_mount()` 只在 `get_fs_type(fstype)` 返回 NULL 时给出 ENODEV；`fs/super.c`、`block/bdev.c` 都没有别的 ENODEV 出口。
- 实测组合：
  - `mount -t mrr_f2fs_ro /dev/sda4` → `Read-only file system`（类型解析成功，走到了 fill_super）；
  - `mount -t mrr_f2fs_userdata /dev/sda4`（甚至非 f2fs 分区）→ 立刻 ENODEV，`dmesg` 无任何输出；
  - 模块本身 `insmod` rc=0，`/proc/filesystems` 有 `mrr_f2fs_userdata`，`rmmod` 后条目随之消失（登记/注销都正常）。
- 结论：v10 里换进去的模块（取自 arch-v4，sha256 `a2efe630…`，5,442,432 B，含 `relying on roll-forward`）在本相机内核上**文件系统类型解析失败**，`f2fs_fill_super` 根本没被调用。相机线原有的 5,442,864 B / `38e44915…` 那份（含 `MRR append reject`）能正常解析，但会把硬断电后的 CP 判为 -117 拒绝。两份都不可直接用。

### 15.3 修法：按当前内核重编，而不是继续搬 .ko
- 源码：`/home/whyyds/mrr-f2fs-userdata-r8-fix`（segment.c 的 MRR 逻辑就在这里，`mrr_restore_append_journal()`）。
- 补丁（`segment.c:4445` 附近）：把
  `if (!((flags & CP_UMOUNT_FLAG) || append) || pack + append > BLKS_PER_SEG(sbi))` 直接 reject，
  改成：`append==0 && pack <= BLKS_PER_SEG` 时打 `MRR append: unclean checkpoint without append blocks, relying on roll-forward flags=0x%x` 并 `return 0`（没有 append 块可回放，上面恢复出的 summary 就是权威）；`pack + append` 超界仍 reject。
- 构建前必须先 `make … syncconfig`：`include/config/auto.conf` 早于 `.config` 时不会重生成，缺 `CONFIG_F2FS_FS=m`，`make M=` 只会产出空的 Module.symvers。
- 产物：`/home/whyyds/mrr-f2fs-userdata-r9-cam/f2fs_mrr_userdata.ko` 5,737,688 B（sha256 `e2c16046…`）；`strip --strip-debug` 后 822,400 B（sha256 `4f757977…`），vermagic `7.2.0-g9814fb2a88ea-dirty`，同时含 roll-forward 与 reject 两条串。

### 15.4 真机实测（串口推送 stripped 版）
- `insmod /run/r9.ko enable_userdata_write=1 diag=1` → 0；`mount -t mrr_f2fs_userdata -o rw,nodiscard,background_gc=off /dev/sda41` → **0**。
- `dmesg`：`recover_inode/recover_data` 回放 31 个 inode、6 条 dentry、31 个 dnode，`err: 0`，`Mounted with checkpoint version = 553ff491`。
- `umount` → 0，mountpoint 干净（CP 已被重写为干净的 unmount 状态）。

### 15.5 v11 包
- 以 v10 ramdisk 树为底，仅替换 `lib/modules/f2fs_mrr_userdata.ko` 为 stripped 的 r9 模块，其余（fsck、selfcheck、mount 脚本、init）保持。
- `out/arch-flash-camss-v11/recovery-camss-v11.img` 100663296 B，sha256 `ce66d12055a68a96bff4bd3db2bc5d17118d7f1dd09c4b3d00d06a56dd2aee11`；
  `recovery_vbmeta-camss-v11-unlocked.img` 1048576 B，sha256 `fa71290a…`（与 v10 相同）；
  ramdisk `/tmp/v11-initramfs.img` 22,928,696 B，sha256 `97ec260c…`，已核 FIT 内嵌副本逐字节一致（偏移 50599872）。
- 待刷。

### 15.6 待办
- v11 首启要看：`/run/selfcheck.txt` rc=0、`dmesg | grep "MRR append"` 是否出现 `relying on roll-forward`、Arch 是否起来（`card0 DRIVER=msm_dpu` + 亮度节点）。
- 之后仍需解决 CCI 无 IRQ（v8 的两条诊断还没上机）。

## v12 实测结论（2026-11-28 下午，真机）

- **音频（已修）**：根因是 `sm8250-huawei-mrr-w29-common.dtsi:743` 的 `backlight@11`（kinetic,ktz8866）用 `enable-gpios=<&tlmm 139>`，与 `pri_mi2s_active` 的 `data0-pins=gpio139` 冲突；ktz8866 先 probe 占走 gpio139 → sound 的 `pinctrl-0` 应用失败 `-EINVAL`。修法：`camss-v1.dts` 末尾 `&backlight { status = "disabled"; };`。实测 `/proc/asound/cards` 出现 card 0，四路 TDM 6144000 Hz 正常。
- **亮度（已修）**：两颗 RT8555 都在 0x31，分别挂 `i2c-11`(0xa8c000) 与 `i2c-2`(0x988000)，使能 TLMM GPIO10/GPIO154。v11 缺 `i2c-2`，`mrr-start-backlight` 永远等不到（-16 EBUSY）。修法：`&i2c2 { status="okay"; clock-frequency=<400000>; /delete-property/ interconnects; /delete-property/ interconnect-names; };`；模块用"200 行、只写亮度、不碰 GPIO"的变体（使能交给固件开机态）。**上限问题**：模块把固件开机值 74 当上限（≈8%），加 `module_param(max_level)` 强制 910 后实测 200/500/820 全部生效。注意：`ceiling` 覆盖必须在 pair 校验之后，否则 `pair mismatch 910 vs 74` → insmod EINVAL 且无日志。
- **相机（仍死，定性为电学）**：新上电时序（先 reset 后上电、掉电不撤 DVDD）+ `data-lanes=<1 2 3 4>` 都无效。CCI queue0（bus20 / gpio101/102）对**不存在的 0x6a 也 timeout**（不 NACK），queue1（bus21）正常 NACK；DT 里无第三方占用 gpio101/102。`vreg_l1c_1p8`(DOVDD) 是 `regulator-always-on`，只有整机真断电才会掉 → 需一次物理断电才能验证"半电锁死/ESD 拉低 CCI"。
- **fastboot 纪律**：刷完 recovery 必须 `fastboot reboot recovery`；`fastboot reboot` 会进鸿蒙（已两次踩）。

## 自动旋转（SLPI / SEE over QRTR）

- 守护进程：`/usr/local/bin/mrr-ssc-gravity`（源码 `/home/whyyds/mrr-ssc-gravity.c`，静态 aarch64），由 `mrr-sensors.service` 拉起。
- **根因（已定位并修复）**：`MSG_SUID_EVENT=0x300` 的 envelope 实际结构是 `{1: suid(请求的 wildcard), 2: {1: msgid=0x300, 2: 实例 8 字节 SUID, 3: payload{data_type}}, 3: default_rate}`。旧代码只把 payload（`0a 05 "accel"`，仅 7 字节）交给 `parse_suid_event`，dtype 命中但读不到 SUID → 打印 `accel listed without instance`。
- 修法：新增 `take_suid()`，dtype 命中但 payload 无 SUID 时回退到 envelope 的 sub-field 2（fixed64）。实测五个 SUID 全部解析成功并发出 25 Hz / on-change 请求：
  `accel suid ...:00000007dd29f10e` 等（每次启动重分配，高位像递增计数器）。
- **仍卡在数据面**：`0x0201 CONFIG` / `0x0202 ONCHANGE` 发到 SSC（service 400，node=9 port=13）后，**没有任何 `0x0401 STD_EVENT` 回来**。已实测排除：
  1. lo/hi 落位 4 种（64/0、0/64、32/32、32/32 互换）全无数据；
  2. 去掉 `sns_std_request` 的 `field3 {1:1,2:0}`（疑似 suspend 块）也无数据。
- **下一步方向**：枚举 qrtr service 400 的**全部实例**（SUID 服务与传感器服务可能不在同一 port），并逐字段核对 `sns_client_request_msg{suid,msg_id,request}` 与 `sns_std_request{payload}` 的字段号；Qualcomm 文档确认 SUID 是 128 位（suid_low/suid_high 各 64 位），事件里只回一个 8 字节值这一点仍存疑。
- 试验产物：`out/_v12mods/mrr-ssc-gravity-v13`（默认 64/0，已安装）、`-v13b`（`MRR_SUID_SPLIT`）、`-v13c`（`MRR_SUID_VARIANT=0..3`）、`-v13d`（去 field3）。回滚副本：设备 `/usr/local/bin/mrr-ssc-gravity.bak-v12`，源码 `mrr-ssc-gravity.c.bak-v12`。
### 旋转数据面（续）：qrtr sendto 死锁，教训记录

- SEE（qrtr service 400 / node 9）**同时只接受一个客户端**。之前用 `nohup` 手动跑过一次守护进程，systemd 又拉起一个新的，两个进程并存：老进程占着客户端位，新进程永远查不到 SUID（日志表现就是连 `SEE node=9 port=13` 都不打印）。
- 排查时用独立探针 + 反复 restart，最终把内核 qrtr 的发送路径搞死：`sendto()` 卡在 **D 状态**，`alarm()` 都杀不掉，只有 SIGKILL 生效。`CONFIG_QRTR=y / QRTR_SMD=y`（内置），**无法 rmmod 重载**，只能重启整机清除。
- SLPI remoteproc 可以单独重启（`echo stop|start > /sys/class/remoteproc/remoteproc0/state`，offline→running 正常），但**清不了内核 qrtr 的死锁**。
- 结论/纪律：调 qrtr 时**只允许一个客户端进程**存在；每次实验前先 `pkill -x mrr-ssc-gravity` 再启动，绝不 nohup 留后台；不要在短时间内高频 restart/新建 qrtr socket，容易触发 flow-control 死锁。
- 当前设备状态：`mrr-sensors.service` 已 stop（避免 CrashLoop 堆 D 状态进程），亮度 550、音频 card0 正常、桌面正常。旋转数据面仍未通。

## 14:32-14:40 fastrpc 模块缺失 —— 自动旋转的物理断因（已闭环，待重启）

- v12 镜像 `/lib/modules/7.2.0-g9814fb2a88ea-dirty` 内**没有任何 fastrpc.ko**；`CONFIG_QCOM_FASTRPC=m` 但 `modprobe qcom_fastrpc` 报 not found，`/dev/fastrpc*` 完全不存在。于是 `mrr-sensors-start` 每次走"仅 QRTR"降级，hexagonrpcd 不启动，SLPI 拿不到 HexagonFS 的 sensors config，SEE 只回类型名不返回实例（即 gravity-sensor-v2 记录的 v2 病态）。
- 修复：用同一份 .config 单独编译 `drivers/misc/fastrpc.ko`（Makefile 里 `obj-$(CONFIG_QCOM_FASTRPC) += fastrpc.o`），strip 后 43,936 B，sha256 `ff7fb915872e20cf83bcc2e2e39d85b193ce4a30d60a76add47b850f6d7a9046`；install 到 `/lib/modules/$(uname -r)/extra/`，depmod 后 `modprobe fastrpc`。加载后立即出现 `/dev/fastrpc-adsp` 与 `/dev/fastrpc-sdsp`。
- DT 侧无需改：`/sys/firmware/devicetree/base/soc@0/remoteproc@*/glink-edge/fastrpc` 三处节点都在（17300000 adsp、5c00000、8300000）。
- 实测：hexagonrpcd 起来后真正开始服务 SLPI 的文件请求（`/run/mrr-hexagonrpcd.log` 里 463 次 readdir/open），说明配置管道已通。但守护进程仍卡在 `qrtr_node_enqueue`（stack: `do_wait_intr_irq -> qrtr_node_enqueue -> qrtr_bcast_enqueue -> qrtr_sendmsg -> sendto`），是上一轮高频探测把内核 qrtr TX 路径堵死（`CONFIG_QRTR=y` 无法 rmmod）。只能整机重启清。
- 已固化（root 是 `/dev/loop0` ext4 rw，持久）：`/etc/modules-load.d/fastrpc.conf` 写 fastrpc；`mrr-sensors-start` 在 slpi_ready 之后 `modprobe fastrpc` 并最多等 30 s 等 `/dev/fastrpc-sdsp`，日志会打 `fastrpc_sdsp=0/1`；v13 ramdisk 的 `lib/modules/` 也塞入 `fastrpc.ko`。
- 新包：`out/arch-flash-camss-v13/recovery-camss-v13.img`，100,663,296 B，sha256 `9bccefec3540d6b8b0a7d2fc12caf78b7514d43e3a669e0005d6323e75ede2db`（v12 + RT8555 max_level=910 + fastrpc 模块）；vbmeta 仍 `fa71290a…`。
- 待做：进 fastboot 刷 v13 → `fastboot reboot recovery`（绝不 `fastboot reboot`）→ 开机验证 `fastrpc_sdsp=1`、`accel suid`、25 Hz 请求、`msgid=0x0401` 样本与 `/dev/input/event*`。
## 15:00-15:10 传感器型号落定：不是 OV13B10，是三星 ISOCELL（ID 0x30C6，判为 S5K3L6）

在上一步（VIO 上电 + gpio48/49 拉高 + MCLK 运行）基础上，用自建 `mrr_cam_pwr.ko`（`regulator_get("vreg_l5c_1p8")` + `of_clk_get(/soc@0/cci@ac4f000/i2c-bus@0/camera@10, 0)` 常开 MCLK）把传感器保持在可访问状态，然后用 `i2ctransfer` 直接扫寄存器：

```
i2ctransfer -y 20 w2@0x10 0x00 0x00 r4@0x10   -> 0x30 0xc6 0xb0 0x00
i2ctransfer -y 20 w2@0x10 0x30 0x0a r3@0x10   -> 0x06 0x00 0x06
i2ctransfer -y 20 w2@0x10 0x01 0x00 r1@0x10   -> 0x00  (standby)
```

结论：
- 芯片在 0x0000 返回 16-bit ID **0x30C6**，是三星 ISOCELL 的 ID 命名法（0x30xx）；OV 系列在 0x0000 不会给出这种规整值。
- 0x300A 的 0x060006 只是三星寄存器空间里的普通值，之前用 OV13B10 驱动去读 0x300A 判 ID 属于“用错寄存器”的误判。
- 结合机型 13MP / 1/3.06" 规格，判定为 **S5K3L6**（13MP，4208x3120，1.12um，4-lane MIPI）。mainline 无 s5k3l6 驱动（本树只有 s5k3m5/s5kjn1），需要移植/新写。
- 寄存器读法确认：三星 16-bit 地址 + 16-bit 数据；用 1 字节读会看到高字节 0x00，属正常。

电气侧最终结论（可固化进 DT）：
- 模块 VIO = `vreg_l5c_1p8`（PM8150A L5，1.8V），不 enable 则 CCI0 的 SDA/SCL 被硬拉低，表现为全地址 timeout。
- `gpio48`(CAM_DVDD_SW) / `gpio49`(CAM_REAR_DVDD) 必须复用成 GPIO 并输出高，否则 DVDD 开关不导通（当前只能靠 mrr_reg 手工写）。
- MCLK（gpio94，CAM_CC_MCLK0）必须在跑，否则传感器不 ACK（掉电后 i2cdetect 只剩 0x50/0x58 两个 EEPROM）。
- EEPROM 0x50/0x58 在总线上，但 CCI 适配器对 0x50 的写-读组合返回 EOPNOTSUPP，暂无法读模块信息。

新增工具：`out/_camtest/mrr_cam_pwr.ko`（6,880 B），源码 `/home/whyyds/matepad-linux-build/mrr-cam-pwr/mrr_cam_pwr.c`；设备端 `/tmp/mrr_cam_pwr.ko` 已 insmod。

## 15:12-15:22 型号确认 S5K3L6，初始化表已跑通，传感器正在出流

1) 型号：寄存器 0x0000 读回 **0x30C6**。Rockchip 公开的 `s5k3l6xx.c`（`drivers/media/i2c/`）里 `CHIP_ID 0x30c6` 与之一致；而 S5K3L8 的 ID 是 **0x30C8**（OPPO R9 dmesg 里 `sensor id: 0x30c8` 可作旁证）。所以模组是 **Samsung ISOCELL S5K3L6**，13MP、1/3.06"、4208x3120、4-lane。之前"OV13B10"的假设正式作废。

2) 拿到完整初始化表（Rockchip s5k3l6xx 4208x3120@30fps，128 条），做成最小模块 `mrr_s5k3l6.ko`：
   - `i2c_get_adapter(20)` + 直接 `i2c_transfer` 到 0x10（不能用 `i2c_new_dummy_device`，0x10 已被 DT 的 camera@10 占用，返回 -EBUSY）
   - `of_clk_get(/soc@0/cci@ac4f000/i2c-bus@0/camera@10, 0)` 保持 MCLK
   - 先读 ID 校验，再整表写入，最后 `0x3C1E=1 → 0x0100=1 → 0x3C1E=0`

3) 真机结果（v12 运行中，未刷机）：
```
s5k3l6: chip id=0x30c6 (ret=0)
s5k3l6: init table written (128/128)
s5k3l6: after stream: mode=0x0001 vts=0x0cbc hts=0x1320
```
再次用 i2ctransfer 复核 `0x0100` = `0x0001`（16-bit），即**传感器当前确实在 streaming**，时序参数与模式表一致。

4) 一个已知小坑：`clk_prepare_enable(cam_cc_mclk0_clk)` 会触发 WARN `cam_cc_mclk0_clk status stuck at 'off'`（clk-branch.c:87）。但 MCLK 实际在输出（传感器能 ACK、能出流），属于 camcc 状态位读回问题，不影响功能，正式驱动里改用 DT `clocks` 走 clock framework 的 enable 顺序再观察。

5) 下一步（未做）：
   - 写成正式 V4L2 subdev 驱动 `s5k3l6.c`（CCI regmap + runtime PM + 4-lane 4208x3120 模式），compatible `samsung,s5k3l6`，接到 `&cci0_i2c0` 的 camera@10；
   - CAMSS 接收链路（csiphy0 → csid → vfe）按 4-lane / link-freq 560MHz 配好，media-ctl 建链后 v4l2-ctl 抓 RAW；
   - DT 固化：`vreg_l5c_1p8` always-on、gpio48/49 hog 成输出高、`dovdd-supply` 指向 L5；
   - 以上和 fastrpc 旋转修复一起打进一个包，**只刷一次**。

工具：`out/_camtest/mrr_s5k3l6.c` / `mrr_s5k3l6.ko`（8,856 B），源码副本 `/home/whyyds/matepad-linux-build/mrr-s5k3l6/`；设备端 `/tmp/mrr_s5k3l6.ko` 已 insmod，当前传感器处于 streaming。

## 15:28-15:55 正式 V4L2 驱动：写完、编过、真机绑定成功

以内核自带的 `drivers/media/i2c/s5k3m5.c`（Linaro，CCI regmap 风格）为模板改出 `s5k3l6.c`，把 Rockchip 的 128 条初始化表原样搬进来：

- 器件：`samsung,s5k3l6`（另外临时挂 `ovti,ov13b10` 以便绑定现有 DT 节点，烧镜像时会改成正确 compatible）
- 依赖：`v4l2-cci.ko`（内核里 `CONFIG_V4L2_CCI=m` 但镜像没带，需单独编出来）
- 绑定方式：`CONFIG_VIDEO_OV13B10=y` 已经占着这个 compatible 且 probe 失败，`driver_override` 在 7.2 上写不进去（Permission denied），所以直接在 of_match_table 里加了 `ovti,ov13b10`，insmod 即自动绑定。

真机结果：

```
s5k3l6 20-0010: MCLK 19200000 Hz
s5k3l6 20-0010: S5K3L6 detected, chip id 0x30c6
```

`media-ctl -p` 里已经出现 `entity: s5k3l6 20-0010 (Sensor, /dev/v4l-subdev24)`，并且 `msm_csiphy0` pad0 上是一条 `<- "s5k3l6 20-0010":0 [ENABLED,IMMUTABLE]`——async notifier 自动连上了。整条拓扑齐备：`s5k3l6 → csiphy0 → csid0 → vfe0_rdi0 → msm_vfe0_video0(/dev/video0)`。

## 15:36-15:55 抓帧前的坑：源码里的无限重试把 insmod 卡死

第一次抓帧 `VIDIOC_STREAMON` 返回 `-1 (Broken pipe)`，camss 打出 `Failed to start media pipeline: -32`（EPIPE = 上下游格式不匹配，sensor 还是 SGRBG10，VFE 要 SBGGR10）。改成 `MEDIA_BUF_FMT_SBGGR10_1X10` 后重编，此时为了"稳一点"在 `identify_sensor()` 里写了一个 `for (ret = -EIO; ret; ) cci_read(...)` 的循环——**没有迭代上限**。sensor 在那一刻不回 ACK（CCI 返回 -6），循环永不退出，`insmod` 卡在 D 状态，连带 `rmmod` 也做不了。

排查到的其他事实：
- 卡住之后 reset 被断言（gpio93 IO=0）、供电被撤，sensor 自然不 ACK；手工把 gpio93 拉高、把 AVDD/DVDD/VIO/MCLK 按顺序重新上电，仍然 -6。
- 0x50/0x58 两个器件在总线上的读值不稳定（0x15/0x03/0x0f），说明**总线本身是通的**（有 ACK、有数据），不是 CCI 挂了。
- `cam_cc_mclk0_clk` 的 `clk_enable_count=1`、rate 19200000，但内核一直打 `cam_cc_mclk0_clk status stuck at 'off'`——怀疑这条 camcc 分支的实际输出状态和软件计数不一致，是后面要单独确认的点。

结论：这条路径没法在运行中自愈，只能重启。已把现场文件全部落到 `/root/`（`s5k3l6.ko`、`v4l2-cci.ko`、`mrr_cam_pwr.ko`、`mrr_cam_vio.ko`、`mrr_reg`）并写好 `/root/cam-setup.sh`（复位→VIO→MCLK→AVDD/DVDD→放复位→读 ID）。

## 驱动修正（已编译，未再加载）

1. `identify_sensor()` 改成**最多 5 次**重试，不再无限循环。
2. 新增模块参数 `skip_power=1`：跳过 regulator/clk/reset，全部交给外部（mrr_cam_pwr + 手工 GPIO），避免驱动和手工上电互相打架。真机验证阶段用这个参数最稳。
3. 电源时序改成：regulator → 等 5ms → MCLK → 等 1ms → reset 拉低 1ms → 放高 → 等 20ms。

## 下一步方案（2026-11-28 记录，待执行）

> 状态：方案已定，**未执行**。当前阻塞：设备重启后进了鸿蒙，需手动进 Linux。
> 目标不是"相机能拍照"，而是 **CAMSS 链路抓到第一帧非空 RAW**。出图之后再谈 ISP/用户态。

### 总原则

1. **先热加载、后进镜像**：阶段 0–3 全部用 `insmod` 验证，不改 DT、不刷机；只有抓到帧才进 v14 包。
2. **一次只改一个变量**：格式、供电、MCLK 分开验证，失败先 dump 现状，不盲改初始化表。
3. **不再写无上限重试**：任何 `for/while` 等硬件状态都必须有次数上限（上次就是这么把 `insmod` 卡成 D 状态的）。
4. `skip_power=1` 只用于调试；正式版必须回到"驱动自己管电"，否则 suspend/resume 必坏。

### 阶段 0：恢复现场（每次重启后都做）

- [ ] 手动进 Linux，`ssh root@mrr-w29.local` 确认在线
- [ ] 确认 `/root` 五件套还在：`s5k3l6.ko`、`v4l2-cci.ko`、`mrr_cam_pwr.ko`、`mrr_cam_vio.ko`、`mrr_reg`
- [ ] 跑 `bash /root/cam-setup.sh`（复位断言 → 断电 → VIO → MCLK → AVDD/DVDD → 放复位 → 读 ID）
- [ ] 读 ID：`i2ctransfer -y 20 w2@0x10 0x00 0x00 r4`，期望 `0x30 0xc6 0xb0 0x00`

判据：ID 对得上才继续。对不上先别碰驱动，按下面顺序查：

1. MCLK 是否真的在跑——`cat /sys/kernel/debug/clk/clk_summary | grep mclk`；日志里的 `cam_cc_mclk0_clk status stuck at 'off'` 目前**只是 WARN**，早前实测传感器仍能 ACK，不能直接当结论；
2. 供电三件套（VIO=L5 1.8V、gpio48/49 输出高、AVDD gpio26）逐项用 `mrr_reg` 复核；
3. 复位 gpio93：`IO=0` 断言、`IO=2` 释放，确认写完回读一致。

### 阶段 1：skip_power 加载 + 拓扑确认

```bash
insmod /root/v4l2-cci.ko
insmod /root/s5k3l6.ko skip_power=1
sleep 1
dmesg | tail -20
media-ctl -d /dev/media0 -p | grep -A4 's5k3l6'
```

判据：

- dmesg 出现 `S5K3L6 detected, chip id 0x30c6`；
- media 图里有 `s5k3l6 20-0010`，且 `msm_csiphy0` pad0 上是 `<- "s5k3l6 20-0010":0 [ENABLED,IMMUTABLE]`；
- 实体编号重启后会变，**一律按名字找，不要沿用 `/dev/v4l-subdev24`**。

失败分支：驱动没绑上 → 查 `lsmod`、`/sys/bus/i2c/devices/20-0010/driver`；`CONFIG_VIDEO_OV13B10=y` 仍占着 compatible 的话，确认 of_match 里的临时 `ovti,ov13b10` 还在。

### 阶段 2：建链 + 统一格式 + 抓一帧（核心步骤）

```bash
media-ctl -d /dev/media0 -l '"msm_csiphy0":1->"msm_csid0":0[1]'
media-ctl -d /dev/media0 -l '"msm_csid0":1->"msm_vfe0_rdi0":0[1]'
media-ctl -d /dev/media0 -l '"msm_vfe0_rdi0":1->"msm_vfe0_video0":0[1]'

for e in '"s5k3l6 20-0010":0' '"msm_csiphy0":0' '"msm_csid0":0' '"msm_vfe0_rdi0":0'; do
  media-ctl -d /dev/media0 --set-v4l2 "$e[fmt:SBGGR10_1X10/4208x3120]"
done

media-ctl -d /dev/media0 -p | sed -n '/s5k3l6/,+6p'

v4l2-ctl -d /dev/video0 --set-fmt-video=width=4208,height=3120,pixelformat=BG10 \
         --stream-mmap --stream-count=1 --stream-to=/root/frame.raw
ls -l /root/frame.raw
```

判据（三条全过才算"抓到帧"）：

1. `v4l2-ctl` 退出码 0，无 `Broken pipe`；
2. `/root/frame.raw` 大小 = **4208×3120×2 = 26,257,920 B**；
3. 内容不是全 0 / 全同值：`python3 -c "import numpy as np;d=np.fromfile('/root/frame.raw',np.uint16);print(d.min(),d.max(),d.mean())"`，`max>min` 且不是单一常数。

### 阶段 3：失败分支（按现象对号入座）

| 现象 | 首查 | 处理 |
|---|---|---|
| `STREAMON` 仍 `-32`（EPIPE） | `media-ctl -p` 看 sensor→csiphy→csid→vfe 四段的 mbus code 是否**全部**是 `SBGGR10_1X10`；有一段还是 `SGRBG10` 就是没设到 | 逐段重设；注意 csiphy/csid 的 pad 编号（csiphy 是 pad1 出，csid 是 pad0 入/pad1 出） |
| 返回 0 但 0 字节 / timeout | `0x0100` 是否仍 `0x0001`；`0x0340` VTS、`0x0342` HTS 是否还是 `0x0CBC/0x1320` | 用 `i2ctransfer` 复核；若被 skip_power 路径跳过初始化，确认 init 表确实写满 128 条 |
| 帧全 0 或常数 | VFE 中断计数：`grep -i vfe /proc/interrupts`；csid 中断 | 中断为 0 ⇒ CSI 没收到数据，转下一行；中断有数 ⇒ 数据到了但格式/打包不对 |
| CSI 无数据 | csiphy lane 配置：DT `data-lanes=<0 1 2 3>`、`clock-lanes=<7>` 与 sensor 表 `0x0114=0x0330`（4-lane）是否一致 | 不一致先改 DT；一致则用 sensor 内置 test pattern（`0x0601`，具体值按 datasheet）分离"sensor 没出图"与"CSI 没收到" |
| `cam_cc_mclk0_clk status stuck at 'off'` 且 sensor 不 ACK | camcc 的 core GDSC 是否上电；`/sys/kernel/debug/pm_genpd/` | 先确保 CAMCC core 域在；再谈分支状态位。不要直接改 clk 框架 |
| insmod 卡 D 状态 | — | 只能重启；下次 insmod 前先确认 ID 能读到 |

补充：**MCLK 频率与初始化表不匹配是已知债务**。表来自 Rockchip 的 24 MHz 配置，本机驱动日志是 19200000 Hz。第一帧可以先不管（能出图说明链路通），但出图后必须二选一：

- 把 camcc 的 MCLK0 设回 **24 MHz**（DT `clock-frequency=24000000` 已经是 24 MHz，实际却是 19.2，说明驱动/时钟树有一处没对齐）；
- 或者按 19.2 MHz 重算 PLL 表（工作量大，不推荐）。

### 阶段 4：出图之后（本轮不做，先记着）

1. 曝光/增益：`0x0202` 曝光、`0x0204` 增益（shift 5），先给保守值，避免第一帧全黑/全白被误判为链路问题；
2. 用户态：BG10 是 16-bit 容器装 10-bit 数据，直接当灰度看会偏暗；先做 `>>2` 再看；
3. 正式集成（**与旋转修复合并成 v14，只刷一次**）：
   - DT：`compatible` 改回 `samsung,s5k3l6`，删掉临时的 `ovti,ov13b10`；
   - `dovdd-supply` 指向 `vreg_l5c_1p8`（模组 VIO 是 L5，不是 L1C）；
   - `clock-frequency` 与 camcc 实际频率对齐；
   - `CONFIG_V4L2_CCI=y`（现在镜像是 m 且没带，必须进内核）；
   - `s5k3l6` 驱动进内核（不要长期靠 insmod）；
   - 保留 `skip_power` 参数但默认 0。
4. 再谈 AF/闪光灯/前摄——那是另一条线。

### 红线（复发过的坑）

- 不要在 streaming 状态直接 `rmmod`：先 `echo 20-0010 > /sys/bus/i2c/drivers/s5k3l6/unbind`，再 `rmmod`；
- 不要同时让驱动和 `mrr_cam_pwr` 管电/管时钟（会互相撤电）；调试期统一 `skip_power=1`；
- 不要盲改 128 条初始化表：先证明"格式/供电/时钟"三件事之一有问题，再动表；
- 刷机一律 `fastboot reboot recovery`，禁用 `fastboot reboot`（会进鸿蒙）。

---

## 19:00-19:25 真机复测：crng 刷屏事故 + 传感器出流成功

### 19.1 crng 刷屏事故（已恢复，未复现）

- **现象**：屏幕停在文本控制台，被 `random: crng init done` 以约 50 行/秒刷了 2.5 小时（时间戳 9412→9413 s）。同期 Wi-Fi 掉线、SSH 不通、USB gadget 串口能打开但写入超时。
- **判读**：`drivers/char/random.c` 里这条 printk 只在 `input_pool.init_bits` 首次跨过 256 位时打印一次；`init_bits` 全文唯一写入点在 `_credit_init_bits()`（727 行），只会单调递增到 256 封顶，**没有任何重置路径**。因此每秒几十条只能是 init_bits 被外部写坏，或 `crng_is_ready` static key 未生效导致中断持续 credit。属内核态异常，不是日志重放。
- **恢复**：fastboot `reboot recovery` → 正常进 Arch。重启后 `dmesg | grep -c "crng init done"` = **1**（6.34 s），桌面正常。
- **复测**：依次加载 `v4l2-cci`、`s5k3l6`（probe 失败与成功两种路径）、`mrr_cam_vio`、`mrr_cam_pwr`，并执行 `mrr_reg` 上电（MMIO 直写），**crng 计数始终为 1**。事故未复现，暂不归因到相机模块；若再现，优先查那次 15:55 的 D 状态卡死残留。

### 19.2 两个真 bug（已修）

1. **`s5k3l6_identify_sensor()` 仍是无界重试**。源码与"已改 5 次"的记录不符：
   ```c
   for (ret = -EIO; ret && ret != 0; ) { ... }   /* 条件恒真 */
   ```
   传感器不 ACK 时 `insmod` 永久卡 D 状态。已改为 5 次、每次 ~11 ms（总 <60 ms）后返回 `-ENODEV`。
2. **`/root/mrr_reg` 丢了执行位**（`-rw-r--r--`）。因此 `cam-setup.sh` 里所有上电 MMIO 写**一直以 "Permission denied" 失败**，sensor 从来没被真正上电，I2C 自然全是 timeout。`chmod +x` 后 `mrr_reg r 0x0f95d000` 立即返回 `0x00000201`，上电后 chip id 读到 `0x30 0xc6`。

### 19.3 `STREAMON -EPIPE` 的根因：像素格式名错了

- 拓扑与格式全部正确（sensor/csiphy/csid/vfe 四段 `SBGGR10_1X10/4208x3120`，link 全 `ENABLED`），但 `VIDIOC_STREAMON` 返回 `-EPIPE` 且**内核一行日志都没有**。
- 定位：`camss-video.c` 中静默返回 `-EPIPE` 的只有 `video_check_format()`。对照 `camss-vfe.c` 的格式表：`SBGGR10_1X10` 只映射到 **`V4L2_PIX_FMT_SBGGR10P`（四字符 `pBAA`）**，表里**没有 `BG10`**。
- 因此 `--set-fmt-video=pixelformat=BG10` 在 S_FMT 时被静默 fallback，`video->active_fmt` 与实际 subdev 格式对不上，`streamon` 的格式校验直接 `-EPIPE`。
- **正确写法**：
  ```sh
  v4l2-ctl -d /dev/video0 --set-fmt-video=width=4208,height=3120,pixelformat=pBAA
  ```
  改后不再 EPIPE，直接进入驱动 `enable_streams()`。

### 19.4 传感器出流成功（当前最好状态）

在 19.2 MHz MCLK 下，驱动写完 128 条初始化表 + mode 表后，`0x0100=0x0001` **写成功**：

```
s5k3l6 20-0010: streaming 4208x3120, hts=4896 vts=3260
```

`0x0100` 回读 `0x00 0x01`，传感器保持在线。**这是第一相机链路第一次真正进入 streaming。**

### 19.5 新结论：MCLK 拉到 24 MHz 反而让传感器 NAK

- 驱动原本只 `clk_prepare_enable`，从不设频率，camcc 默认给 **19.2 MHz**，而初始化表按 24 MHz 编写（已知债务）。
- 给驱动加上 `clk_set_rate(mclk, 24000000)` 后：`stream mclk set ret=0 rate=24000000`，`clk_summary` 确认 `cam_cc_mclk0_clk` = 24000000，但紧接着 `Error writing reg 0x0100: -6`（CCI NACK），传感器掉线，必须重新上电才能恢复。
- 加 5 ms 稳定延时（防止 set_rate 门控输出）后**仍然 NAK**。结论：**当前 camcc 的 24 MHz 路径本身有问题**（PLL/分频或 GDSC），不是单纯"没设频率"。19.2 MHz 是目前唯一能让 sensor 出流并保持应答的配置。
- 待办：查 camcc `mclk0_clk_src` 的 24 MHz 档位（`cam_cc_pll0` 的分频表）与 GDSC 上电顺序，再决定是修时钟树还是按 19.2 MHz 重算 PLL 表。

### 19.6 当前卡点：出流了但 VFE 收不到帧

- `v4l2-ctl --stream-mmap --stream-count=1` 在 20 s 内拿不到帧，`frame.raw` 0 字节，`timeout` 杀掉进程。
- 中断计数：`camss_msm_vfe0` **8** 次、`camss_msm_csid0` **7** 次、`camss_msm_csiphy0` **0** 次（不是 30 fps 的帧率量级）。
- 说明：sensor 在出流、CCI 正常，但 CSI/VFE 没有稳定的帧完成。下一步按顺序查：
  1. DT `data-lanes` / `clock-lanes` 与 sensor `0x0114=0x0330`（4-lane）是否一致；
  2. csiphy 的 `link-frequencies` 与 sensor 实际数据率（19.2 MHz 输入下比表值低 20%）；
  3. CSID 的虚拟通道与 VFE RDI 配置；
  4. 用 sensor test pattern（`0x0601`）分离"sensor 没出图"与"CSI 没收到"。

### 19.7 设备现状（19:25）

- 相机模块已全部卸载；桌面 kwin 929 / plasmashell 938 正常；`crng` 计数 0（本轮 `dmesg -C` 后无新增）；uptime 18 min。
- 遗留 failed unit：`mrr-microphone-route`（旧账）、`systemd-modules-load`（`/etc/modules-load.d/mrr-refgen.conf` 仍在 modprobe 已内置的 `qcom_refgen_regulator`，报 `Invalid argument`；删该 conf 即可，不影响功能）。

---

## 20:00-20:30 追 link-frequencies：20% 偏差被定量排除；24 MHz 时钟树查清并修好

### 20.1 link-freq 到底从哪来（重要，先纠正一个误解）

- DT 里**有** `link-frequencies = /bits/ 64 <560000000>`（`camera@10/port/endpoint`，实机 `/proc/device-tree` 读回 0 560000000）。
- 但 **camss 不读 DT 的这个属性**。调用链是：
  `camss_get_link_freq()` → `camss_find_sensor_pad()` → `v4l2_get_link_freq(pad, bpp, 2 * lanes)`；
  后者先看 sensor 的 `get_mbus_config`，没有就取 **sensor subdev 的 `V4L2_CID_LINK_FREQ` 控制项**，再退到 `V4L2_CID_PIXEL_RATE` 估算（并 `pr_warn_once`）。
- 我们的驱动注册了只读菜单 `V4L2_CID_LINK_FREQ = 560 MHz`，所以 camss 实际拿到的就是 560 MHz。DT 那条只是"文档"，改它不会有任何效果。

### 20.2 560 MHz 是唯一消费者，且只影响 D-PHY settle

全树只有两处用 link_freq：

| 位置 | 用途 | SM8250 上是否有差别 |
|---|---|---|
| `camss-csiphy.c: csiphy_set_clock_rates()` | `link_freq/4` 选 csiphy timer 时钟 | **无**：`csiphy_res_8250` 的 `csiphy0_timer` 只有 300 MHz 一档 |
| `camss-csiphy-3ph-1-0.c: csiphy_settle_cnt_calc()` | 算 D-PHY `settle_cnt` | **有**，见下 |
| `camss-csid.c: csid_set_clock_rates()` | `link_freq/4` 选 `csi0..3` 时钟 | **无**：8250 的时钟叫 `vfe0_csid`/`vfe0_cphy_rx`，名字不命中，整段跳过 |
| `camss-vfe.c` | 用 `V4L2_CID_PIXEL_RATE`，且只对 `VFE_LINE_PIX` 生效 | **无**：我们走 RDI |

settle 公式（timer=300 MHz，`timer_period=3333 ps`）：

```
ui            = 1e12 / link_freq / 2
t_hs_settle   = 85000 + 6 * ui
settle_cnt    = t_hs_settle / 3333 - 6      // 整数除法
```

| link_freq | t_hs_settle | settle_cnt |
|---|---|---|
| 560 MHz（当前广告值） | 90352 ps | 27 − 6 = **21** |
| 448 MHz（560 × 0.8，若真按 19.2 跑） | 91696 ps | 27 − 6 = **21** |
| 400 MHz | 92500 ps | 27 − 6 = **21** |
| 300 MHz | 94996 ps | 28 − 6 = **22** |

**结论：19.2 MHz 造成的 20% 数据率折扣（560 → 448）落在同一档 settle=21，不会让 PHY 采样点错位。**
要跨到 22 得把 link_freq 降到约 330 MHz 以下。所以"19.2 比 24 低 20% 导致 VFE 收不到帧"这个假设**不成立**；它真正的后果只是帧率 ×0.8（30 → 24 fps）。也不必为此重算 PLL 表。

### 20.3 camcc 24 MHz 这条债，已查清并修掉

`camcc-sm8250.c` 的频率表：

```c
static const struct freq_tbl ftbl_cam_cc_mclk0_clk_src[] = {
	F(19200000, P_BI_TCXO, 1, 0, 0),                        /* TCXO 直出 */
	F(24000000, P_CAM_CC_PLL2_OUT_EARLY, 10, 1, 6),         /* pll2(1.44G)/10/6 */
```

- 24 MHz 档依赖 `cam_cc_pll2`。实测 `clk_summary` 里 `cam_cc_pll2` 的 hw_enable 是 **N**：`cam-setup.sh` 用 MMIO 裸写 branch，从不走 CCF，所以没人 `prepare` 过 PLL2 → RCG 报 24 MHz，但**输出是死的**。
- 驱动加 `clk_prepare_enable(mclk)` 后再看：`cam_cc_pll2 enable=1 prepare=1 hw=Y`、`cam_cc_mclk0_clk 24000000 Y`。**24 MHz 路径本身没问题**，不需要改 camcc。
- 顺手修掉两个坏习惯：
  1. 频率改到 `probe()` 里编程（此时时钟未使能），**禁止在出流时 `clk_set_rate`**——在线切 RCG 会 gate 输出。
  2. `skip_power` 的 `power_off` 不关 MCLK（`clk_rcg2_shared_ops` 会在关闭时把 RCG park 到安全父时钟，重新打开未必还原分频）。

### 20.4 新卡点：传感器在"驱动绑定"之后就失联（与 link-freq 无关）

用加满日志的模块（`post_delay_ms`、`pre-stream` 探针）逐点测量：

| 时刻 | 操作 | 结果 |
|---|---|---|
| probe | 读 chip id 0x0000 | **ret=0，0x30c6** |
| probe | 写 0x0100 = 0（首次 CCI 写） | **ret=0** |
| probe 内 msleep(1500) 后再测 | 读 id / 写 0x0100 | **都 ret=0**（PM 持有期间不会死） |
| probe 结束（`pm_runtime_put`）后 | 再访问 | **-6 ENXIO** |
| 重新 insmod（不重上电） | 读 chip id | **-6** |
| 再跑一次 `cam-setup.sh` | 读 chip id | **0x30c6 恢复** |

- 出流时 `enable_streams()` 第一条就是 init 表的 `0x0100=0x0000`，此时传感器早已不在线 → `init table (130 regs) ret=-6`。
- 逐条排查"复活"手段：单独抬 `0x0f51a004`/`0x0f530004`/`0x0f531004`/`0x0f95d004` 任一路都**无效**，单独做复位脉冲也无效；只有 `cam-setup.sh` 的完整序列（4 路先写 `0x240` 配置成输出、断电、再按序抬升 + 复位脉冲）才恢复。→ 是**掉电**，不是单纯复位。
- 已排除：link-frequencies、mbus 格式、lane 数、MCLK 使能本身（时钟泄漏保持开启时，重跑 cam-setup 后裸 I2C 读写正常）。
- 待办（下一步按顺序）：
  1. 在 s5k3l6 绑定/解绑前后对比 `/sys/kernel/debug/regulator/regulator_summary` 的 enable_count，看是哪一路（`camera_wide_vana` / `vreg_l3c_1p2` / `vreg_l1c_1p8` / `vreg_l5a_0p88`）被关掉；
  2. 把 `cam-setup.sh` 那 4 路 GPIO 与 DT/regulator 框架对应起来，改成走 regulator/GPIO 框架（现在 MMIO 裸写，框架完全不知情，任何一次 `regulator_disable` 都会把传感器打死）；
  3. 在此之前，**任何"出流测试"都必须先跑 `cam-setup.sh`，且不要把驱动 bind/unbind 当成无副作用操作**。

### 20.5 本轮新增脚本（`.scratch/`）

`mrrsh.sh`（改走 `mrr-w29.local`，IP 会漂）、`cam-pll2-test.sh`/`cam-pll2-test2.sh`/`cam-pll2-test3.sh`（频率+时钟交叉实验，支持 `MOD/MHZ/EXTRA` 环境变量）、`cam-hardreset.sh`、`cam-ownpower.sh`、`cam-cci-state.sh`、`cam-idle-death.sh`、`cam-revive-bisect.sh`、`cam-raw-write{,2,3}.sh`、`cam-after-fail.sh`、`cam-fast.sh`、`cam-buscheck.sh`。

> 注：本轮多次重启，平板 IP 在 `.124` / `.223` 之间漂，SSH 一律用 `root@mrr-w29.local`。

---

## 21:40-22:00 通了：根因是「8 位寄存器用 16 位写」

### 21.1 一句话结论

**`0x0100`（MODE_SELECT）是 8 位寄存器，我们一直用 `CCI_REG16(0x0100)` 写。**
CCI 16 位写按大端拆两字节，`0x0001` 实际写成 `0x0100=0x00, 0x0101=0x01` —— 传感器**从未离开 standby**；而 16 位回读 `0x0100` 恰好返回 `0x0001`，与 `S5K3L6_MODE_STREAMING` 相等，判断"开流成功"永远通过。所有写都 ret=0、CCI 一切正常，但 MIPI 上没有任何数据。

改成 `CCI_REG8(0x0100)` 后，**第一次尝试就抓到完整帧**（16,423,680 B）。

### 21.2 真值来源（关键）

找到一份真实的 mainline S5K3L6 驱动提交（Vincent Cloutier，Librem 5 后摄，2026-06 linux-media RFC），其寄存器定义是权威对照：

| 寄存器 | mainline 宽度 | 我们原来 | 后果 |
|---|---|---|---|
| `0x0100` MODE_SELECT | **CCI_REG8** | CCI_REG16 | **开流位落到 0x0101，永远 standby** |
| `0x0114` LANE_MODE | **CCI_REG8** | CCI_REG16 | 写 `0x0330` 实际是 `0x0114=0x03, 0x0115=0x30`（0x03 正好是 4 lane，所以没暴露） |
| `0x3c1e` PLL_PD | **CCI_REG8** | CCI_REG16 | 高位溢到 `0x3c1f`，无害 |
| `0x0601` TEST_PATTERN | **CCI_REG8** | CCI_REG16 | 同上 |
| `0x0002` | **REVISION（8 位）** | 当"帧计数器"读 16 位 | **之前所有 "fcnt STUCK" 全是假警报**：0xb0 是 revision，当然不变 |

mainline 的开流顺序（已照抄进驱动）：

```
0x3c1e = 1        // PLL power-down
写 crop / mode / common / format 表
0x0100 = 1        // stream on（8 位！）
0x3c1e = 0        // PLL release
```

### 21.3 顺带纠正的两个"历史悬案"

1. **hts `0x1320`(4896) vs `0x2650`(9808) 不是冲突，是 lane 数不同。**
   HTS 需满足 `width×10bit ≤ link_rate×lanes×line_time`：4 lane @600 MHz 链路，4896 够用；2 lane 才要 9808。我们 4 lane，所以 `0x0342=0x1320`、`0x0820=1200`、`0x0340=0x0cbc` 本来就自洽。
2. **`0x0136=0x1800` 是 24 MHz 的正确编码**（`= MCLK_Hz/256`；mainline 的 `0x1900` = 25 MHz）。24 MHz 下 PLL2 由 `clk_prepare_enable` 拉起即可，不需要改 camcc。

### 21.4 驱动改动（`out/_camtest/s5k3l6.c`，WSL 构建副本已同步）

- `S5K3L6_REG_CTRL_MODE` 改 8 位，`S5K3L6_MODE_STREAMING` 改 `0x01`。
- 新增 mainline 风格 format 编程块（表后追加，全部可调）：crop `0x034c/034e/0344/0346/0348/034a`、`0x3090/0x314a/0x3238/0x380c`、`0x0112=0x0a0a`(RAW10)、`0x0114=lanes-1`、**`0x030e=0x64`(OP PLL multiplier)**、`0x0820=1200`、`0x0342=hts`、`0x0340=vts`。
- 新增模块参数：`lanes_minus1`(3) `op_pll_mult`(0x64) `link_rate`(1200) `hts_reg`(0x1320) `vts_reg`(0x0cbc) `data_format`(0x0a0a)。
- `0x3c1e` 的 assert 提到 init 表之前（mainline 顺序），仍为 8 位写。

### 21.5 实测结果

```
insmod s5k3l6.ko skip_power=1        # mclk_hz 默认已是 24000000
v4l2-ctl -d /dev/v4l-subdev24 --set-ctrl=test_pattern=1
v4l2-ctl -d /dev/video0 --set-fmt-video=width=4208,height=3120,pixelformat=pBAA \
         --stream-mmap --stream-count=2 --stream-to=/root/f2.raw
```

| 项目 | 结果 |
|---|---|
| 单帧字节数 | 16,423,680 = 4208×3120×10bit，行 stride **5264**（5260 + 4 字节 16B 对齐填充） |
| 测试图案（`0x0601=1`） | 3120 行全长有数据，连拍 2 帧正常 |
| 真实场景（镜头遮挡/暗） | 全帧均匀噪声 + 弱垂直渐变 = 传感器正常，只是没光 |
| 增益响应 | exposure=2000 下 gain 1/4/16 → mean 29.7 / 41.5 / 48.8（单调） |
| 帧率 | 30 帧 1360 ms ≈ **22 fps**（24 MHz 理论 28.9，扣启动/取帧开销） |
| exposure=3250 时 | 只剩前 ~20 行有数据（exposure 逼近 VTS 会破坏出流，硬限制） |

### 21.6 待办

1. `exposure` 上限改为 `vts - 8`（现 max=3256 会踩出流边界）。
2. 删掉 `0x0002` 假帧计数诊断。
3. 预览链路：RAW10 → softISP（debayer/AWB/CCM）→ KWin 可用格式，参考 `out/research/dagu-mainline-linux`。
4. 前摄（csiphy2）待确认。
5. `cam-setup.sh` 仍是 MMIO 裸写电源；驱动 power 路径接管后才能去掉 `skip_power=1`。

### 21.7 新增/更新文件

- `out/_camtest/s5k3l6.c`（修好的源码）、`out/_camtest/s5k3l6-w8.ko`
- `.scratch/cam-run.py`（一键 上电→加载→配 pipeline→出流→统计，`MOD/PARAMS/SECS` 环境变量）
- `.scratch/cam-patch-fmt.py`、`.scratch/cam-patch-width.py`（幂等补丁脚本）
- 设备端：`/root/mkpng.py`、`/root/mkpng2.py`（RAW10 抽取 + 对比度拉伸预览）

---

## 22:00-22:20 预览链路打通：RAW10 解包格式搞错了

### 22.1 一句话结论

出流之后画面一直是「紫绿大色块 / 网点噪声」，根因不是传感器也不是曝光，而是**预览程序把 MIPI RAW10 当成"连续位流"解包**。

`pBAA`(`SBGGR10P`) 是标准 MIPI CSI-2 RAW10：每 5 字节装 4 个像素，**前 4 字节是 P0..P3 的高 8 位，第 5 字节才是这四个像素各自的 2 位低位**。而原来的代码按"10 bit 连续拼位"解：

```c
/* 错： */
out[0] = (b0 << 2) | (b1 >> 6);
out[1] = (b1 << 4) | (b2 >> 4);
out[2] = (b2 << 6) | (b3 >> 2);
out[3] = (b3 << 8) | b4;
```

后果：每组 4 个像素里只有第 1 个大致正确，第 2/3/4 个分别被放大 16/64/256 倍后按 10 bit 回绕，形成**严格 4 像素周期的垃圾**。4×4 盒式平均后，垃圾被平均成"blur 的鬼影"，所以能隐约看出键盘/灯罩的轮廓，但颜色完全是错的。

```c
/* 对： */
out[0] = (b0 << 2) | ((b4 >> 0) & 3);
out[1] = (b1 << 2) | ((b4 >> 2) & 3);
out[2] = (b2 << 2) | ((b4 >> 4) & 3);
out[3] = (b3 << 2) | ((b4 >> 6) & 3);
```

改完后同一场景的「色彩活跃度」（每像素 `|R-G|+|B-G|` 均值）从 **77.9 掉到 16.3**，画面立刻正常。

### 22.2 Bayer 相位：必须实测，不能猜

降采样去马赛克时要把 4×4 块里的 16 个像素分成 R/G/B 三组，这个「相位」错了就是彩虹斑。两种错误方式都踩过：

- **自动化打分不可靠**。用「R/G、B/G 比值的空间抖动」当分数，在低饱和场景下两个 CFA 家族的分数只差 2.5%（0.16415 vs 0.16008），而**同一家族内 R↔B 互换的分数完全相同**（RGGB 与 BGGR 只差 R/B 谁在哪个角），算法根本分不出来。
- **正确做法是关掉自动白平衡，拿白墙当基准**。暖光下的白墙必须 `R > B`：

| 相位 | 白墙 R/G/B（AWB 关闭） | 判定 |
|---|---|---|
| `rx=1, ry=0` | R 93.3 / G 106.1 / **B 85.7** | ✅ R > B，符合暖光 |
| `rx=0, ry=1` | R 85.7 / G 106.0 / **B 93.2** | ❌ R < B，偏冷 |

结论：**`bayer_rx = 1, bayer_ry = 0`**，即偶数行是 `G R G R`、奇数行是 `B G B G`。肉眼验证也一致——这个相位下键盘、灯罩、网页都是白的；另一个相位整幅发橄榄绿、墙发紫。

代码里保留 `CAM_AUTO_PHASE=1` 可选开启自动检测，但**默认关闭**，因为分数差太小，误判会直接毁掉颜色。

### 22.3 顺带补的图像处理

| 项 | 做法 | 效果 |
|---|---|---|
| 黑电平 | 解包值先减 `BLACK=48` 再归一化 | 暗部不再发灰，对比度回来 |
| gamma | `gl[i] = pow(v, 0.55)`，1024 项查表 | 阴影提亮，避免整幅糊成一片 |
| 自动曝光 | 统计 gamma 后均值，目标 0.42，阻尼 0.15 | 3~5 帧收敛，实测 gain 稳定在 2.3~3.1 |
| 自动白平衡 | 灰度世界，限幅 0.5~3.0 | 冷暖基本正确，可用 `CAM_NO_AWB=1` 关闭 |

注意 AE 的统计必须**乘上当前增益**再和目标比，否则统计量与增益无关会一路冲到 64 倍（这个坑也踩了一次，画面全白）。

### 22.4 预览链路

```
S5K3L6 (4208x3120 RAW10)
  -> camss csid/vfe -> /dev/video0 (multiplanar, pBAA, stride 5264)
  -> cam-preview   （4x4 盒式去马赛克 -> 1052x780 RGB24，30 fps）
  -> gst-launch fdsrc ! rawvideoparse ! videoconvert ! glimagesink
  -> KWin Wayland 窗口
```

设备上新增：

- `/usr/local/bin/cam-preview`：采集 + 去马赛克 + AE/AWB，输出 RGB24 到 stdout
- `/usr/local/bin/cam-preview-ui`：包好 Wayland 环境变量 + GStreamer 管道，直接跑就能出窗口

```bash
# 启动（以桌面用户 mrr 运行，root 会话里跑会没有 Wayland 显示）
su mrr -c "setsid /usr/local/bin/cam-preview-ui >/tmp/ui.out 2>&1 < /dev/null &"

# 停止
pkill -u mrr -f cam-preview; pkill -u mrr -f gst-launch

# 看帧率/增益
tail -f /tmp/cam-prev.log
```

实测：**30 fps 稳定**，1052x780 输出，CPU 单核占用约 35%（盒式去马赛克 + 解包是纯内存带宽活）。

### 22.5 已知问题与后续

1. **画面偏软**。13MP 定焦模组对着 40cm 桌面已经出了景深范围，不是我们的管道问题；要验证清晰度得拍远景。
2. **没有 3A 精细化**。现在是灰度世界 + 全画面均值，遇到大面积单色会偏；要做得像样需要分区权重 + 肤色保护。
3. **没做颜色校正矩阵（CCM）**。传感器原生 RGB 没有标定矩阵，颜色只能算"合理"，不能算"准确"。
4. **窗口没有边框/标题**，`glimagesink` 只管画不管窗管，切窗口得靠 `pkill`。
5. **驱动侧还依赖 `skip_power=1` + `cam-setup.sh` 裸写 MMIO 上电**，电源路径要真正接到 regulator/framework 才能自动起。
6. `exposure` 上限仍是 `vts-8` 之外的坏值，会在接近出流边界时截断。

### 22.6 新增/更新文件

- `.scratch/cam-preview.c`：预览程序（解包修复 + 相位 + gamma + AE/AWB），已同步 `out/_camtest/cam-preview.c`
- 设备 `/usr/local/bin/cam-preview`、`/usr/local/bin/cam-preview-ui`
- `.scratch/prev-*.sh`：编译/抓帧/相位对比/启动截屏 一系列脚本
- `.scratch/cam-patch-phase.py`：相位与 AWB 开关的补丁脚本

### 22.7 画面方向

模组在平板上是倒装的，直接出图上下颠倒。`cam-preview` 里加了翻转开关：

- **默认 `flip_v = 1, flip_h = 1`（即 180° 旋转）**——实测反馈先是"上下颠倒"，只翻上下之后又变成"左右颠倒"，说明模组是整体转了 180° 而不是单纯的垂直倒装；
- `CAM_FLIP=` 环境变量可覆盖：`v` 只翻上下、`h` 只翻左右、`vh` 两轴都翻、空串不翻。

翻转是**按 4 像素的整行/整列组**镜像的（`yy = (OUT_H-1-y)*4`、`xx = (OUT_W-1-x)*4`），组内像素顺序不变，所以 4×4 盒式去马赛克的 Bayer 相位不会被破坏，颜色不会因此出错。

---

## 22:40-22:50 前摄：CCI1 已启用，但总线上仍无任何 ACK

### 22.8 本轮改动

- `dts/sm8250-huawei-mrr-w29-camss-v1.dts` 增加 `&cci1 { status = "okay"; };`。
- 用 v13 的 kernel/ramdisk 原样重打包，只替换 DTB，生成 `out/arch-flash-camss-v14/`。
- 已刷 `recovery` + `recovery_vbmeta`，并按约束用 `fastboot reboot recovery` 回 recovery。

### 22.9 结果

- `i2c-qcom-cci ac50000.cci` 已 probe，系统新增 `i2c-22` / `i2c-23` 两条 CCI1 总线。
- 前摄供电脚本 `/root/cam-front-up.sh` 能把 AVDD(26)、VDIG(153)、RESET(78) 拉高，MCLK2 gate 也能置 1；但 `mrr_cam_front` 报 `mclk2 en=0x80000001 (STILL HALTED)`，MCLK2 的 RCG root 仍是 `0x80000000`。
- 手动把 GPIO96 从 GPIO 改成 `cam_mclk`（north tile `0x0f960000=0x84`）后，CCI1 仍是 `master 0 queue timeout (hw=0x10070000 irq=0)`；`i2c-22/23` 全地址无 ACK。
- 把 CCI1 控制器 unbind/bind、手动置 `cam_cc_cci_1_clk` root/branch 后，branch 仍读回 `0x80000001`，没有恢复。
- 结论：**CCI1 控制器和总线已经存在，但前端没有任何 I2C 设备应答；当前卡点从“CCI1 没使能”推进到“前摄供电/MCLK2 或总线物理层”。**

### 22.10 下一步

1. 先把 MCLK2 真正跑起来：确认 `cam_cc_mclk2_clk_src` 的 RCG root 与 PLL2/TCXO 父时钟，不能只置 branch gate。
2. 核对 VDIG(153) 的 egpio 输出是否真的到达模组，以及 AVDD(26) 是否与后摄共用时被后摄电源路径拉掉。
3. 若 MCLK/电源都正常仍无 ACK，再查前摄 flex 是否插好、CCI1 的 105/106 是否被厂商改到别的管脚。

### 22.11 根因：TITAN_TOP_GDSC 没开，MCLK2 写寄存器全是 0

继续查 MCLK2 时发现，`cam_cc_mclk2_clk` 在 `clk_summary` 里显示 `hw=Y`、24 MHz，但直接读寄存器：

- `0x0ad05038 = 0x80000000`（RCG root 全 0）
- `0x0ad0503c = 0x00000000`（CFG 全 0）
- `0x0ad05050 = 0x80000001`（branch bit0=1，但 halt bit31=1）

同时 `pm_genpd_summary` 里 `titan_top_gdsc` 是 **off-0**，`dmesg` 有 `cam_cc_mclk2_clk status stuck at 'off'`。也就是说：

1. CAMCC 的 MCLK2/CCI1 寄存器位于 `TITAN_TOP_GDSC` 电源域；
2. 电源域没开时，写 `0x5038`/`0x5050` 读回仍是 0，branch 永远 halt；
3. 后摄能工作，是因为 CAMSS 开流时把 TITAN 拉起来了；前摄单独上电没有消费者。

修复方式：在 DTS 的 `/front-mclk` 节点加 `power-domains = <&camcc TITAN_TOP_GDSC>`，模块里 `pm_runtime_enable()` + `pm_runtime_get_sync()`。另外 `clk_set_rate(24MHz)` 在缓存 rate 已经是 24 MHz 时是 no-op，RCG 不会编程；模块先 `clk_set_rate(19.2MHz)` 再 `clk_set_rate(24MHz)` 强制写 root。

结果：

- `titan_top_gdsc on`
- `0x0ad05038 = 0x00000000`，`0x0ad0503c = 0x00002513`，`0x0ad05050 = 0x00000001`
- `MCLK2 after: 24000000 Hz, prepared+enabled`
- 扫描时 `cam_cc_cci_1_clk` 的 enable count 为 1、hw=Y

### 22.12 电源/MCLK 都正常后仍无 ACK

在 v17 上把 CCI1 两条总线都降到 **400 kHz**，再确认：

- GPIO96 为 `cam_mclk` function 1，手动把 drive 从 `0x04` 提到 `0xc4`；
- `cam-front-up.sh` 后 `avdd=3 vdig=3 rst=3`；
- `mrr_cam_front` 用 `mdelay` 做了完整 reset 脉冲；
- 扫描期间 CCI1 时钟确实在跑。

`i2cdetect -y 22/23` 仍然全地址无 ACK，dmesg 仍是 `master 0 queue timeout (hw=0x10070000 irq=0)`。

### 22.13 结论与下一步

软件侧能做的已经做完：**CCI1 控制器、CCI1 时钟、TITAN 电源域、MCLK2 24 MHz、AVDD/VDIG/RESET 都已确认处于工作状态，但前摄模组没有任何 I2C 应答。** 现在问题在模组/排线/供电的物理层，不在 CCI 驱动或 DTS。

建议按下面顺序做硬件确认：

1. 断电重插前摄 flex，确认座子没有虚焊/反插；
2. 示波器或频率计量 GPIO96（模组端 MCLK2）是否真有 24 MHz；
3. 量 `CAM_FRONT_AVDD`、`CAM_FRONT_VDIG` 在模组端是否为预期电压；
4. 若 MCLK/电压都到模组仍无 ACK，换一个已知好的前摄模组排除模组损坏。

### 22.14 真正的最后一环：VIO 1.8 V 没有消费者

按后摄“把电源接进 regulator 框架”的思路回头查，`cam_vio-supply = <&pm8150a_l5>` 在 mainline DTS 里只有定义、没有任何 consumer，`vreg_l5c_1p8` 的 `num_users` 一直是 0。前摄的 I2C 上拉和传感器 I/O 都挂在这条 1.8 V 上，VIO 没开时 CCI1 能发时钟但总线没有上拉参考，所以永远等不到 ACK。

修复：

- `/front-mclk` 节点加 `vio-supply = <&vreg_l5c_1p8>`
- 模块里 `devm_regulator_get(..., "vio")` + `regulator_enable()`

v18 实测：

- `VIO enabled, 1800000 uV`
- `vreg_l5c_1p8` 的 `use/open` 变成 `1/1`
- `i2cdetect -y 22` 第一次出现设备：
  - `0x20` 有 ACK
  - `0x50` 有 ACK
- `i2c-23`（master1）仍然全空

### 22.15 前摄器件确认：Hi846，chip ID 0x0846

- `0x50` 是 EEPROM，256 B 校准数据，首字节 `15 30 36 46 ...`，没有可读 ASCII 型号。
- `0x20` 是 live sensor，不是 EEPROM；`i2cdump` 两次结果在 0x00、0x90 等位置会变。
- 一开始被 8 位地址的 `i2cdump` 误导了：`0x20` 对 8 位读也有返回，但那是寄存器别名/当前状态，不是 chip ID。
- 真正按 Hi846 的 16 位寄存器地址读：
  - `w2@0x20 0x0f 0x16 r2` → `0x46 0x08`
  - `w2@0x20 0x0f 0x17 r2` → `0x08 0x00`
  - 即 `HI846_REG_CHIP_ID_L = 0x46`、`HI846_REG_CHIP_ID_H = 0x08`，**chip ID = 0x0846**，与 mainline `hi846.c` 的 `HI846_CHIP_ID_L/H` 完全一致。
- 结论：前摄是 **Hynix/HiMax Hi846**，8 MP，I2C 地址 `0x20`，16 位寄存器地址，4-lane MIPI。之前写的 `0x29d8` 是误读，作废。

### 22.16 复位极性确认

- GPIO78 拉低：`0x20` 立刻 NACK，说明**低电平是 reset asserted**；
- GPIO78 拉高：`0x20` 恢复 ACK，说明高电平释放复位，和厂商 `gpio-reset` 低有效一致。

下一步：在 `&cci1_i2c0` 下加 `hynix,hi846` 节点，`reset-gpios = <&tlmm 78 GPIO_ACTIVE_LOW>`，接到 CSIPHY2 endpoint；内核已有 `drivers/media/i2c/hi846.c`，但当前 `CONFIG_VIDEO_HI846` 未开，需要编成模块并加载，先让 driver probe 读到 0x0846，再谈出流。

### 22.17 Hi846 驱动 probe 成功

v19 把 `CONFIG_VIDEO_HI846=y` 编进内核，DTS 加：

- `&cci1_i2c0` 下 `camera@20`，`compatible = "hynix,hi846"`，`reset-gpios = <&tlmm 78 GPIO_ACTIVE_LOW>`
- `&camss` 增加 `port@2` / `csiphy2_ep`
- endpoint 4 lane，`link-frequencies = <80000000 200000000>`

第一次起机时 hi846 在 0.6 s probe，MCLK2 还没开，报：

```text
hi846 22-0020: i2c read error: -110
probe with driver hi846 failed with error -5
```

v20 修掉 sensor 节点和 `/front-mclk` 同时申请 GPIO96 的 pinctrl 冲突（sensor 节点不再带 `mclk2_active`，MCLK 只由 `/front-mclk` 管），然后手动：

```sh
insmod mrr_front_mclk.ko
cam-front-up.sh
echo 22-0020 > /sys/bus/i2c/drivers/hi846/bind
```

日志终于出现：

```text
hi846 22-0020: External clock freq should be 25000000, not 24000000.
hi846 22-0020: chip id 08 46 using 4 mipi lanes
```

说明 driver 已经识别到 **Hi846、chip ID 0x0846、4-lane**。25 MHz 只是 mainline 的警告，厂商给的是 24 MHz，实测 24 MHz 下 chip ID 能正常读，先保留 24 MHz。

当前遗留：

- hi846 是 built-in，起机时早于 MCLK/VIO 上电，必然先 probe 失败；需要在 DTS 里把 sensor 的 probe 延后（或缺省 `status = "disabled"`，等 front-mclk 起来后再 bind），或把 front-mclk 的 MCLK/VIO 初始化提前到 built-in 阶段。
- media-ctl 里能看到独立 entity：

```text
- entity 329: hi846 22-0020 (1 pad, 0 link, 0 routes)
```

  但到 `msm_csiphy2` 的 link 还是 0，说明 async notifier 还没把 sensor 跟 CSIPHY2 连起来，下一步要查 `port@2`/endpoint 匹配和 camss notifier。





### 22.18 前摄 media 链路建立与 STREAMON

v21–v23 连续三次刷机，把“驱动 probe 成功”推进到“media 链路完整、STREAMON 能进去”。

**v21：在 notifier bound 里建 link**

原因：`camss_subdev_notifier_complete()` 要等 notifier 里所有连接都 bound 才执行，后摄的 async 连接一直挂着，complete 永远不来，所以 hi846 的 entity 有但 0 link。

改 `camss.c`：

- `camss_subdev_notifier_bound()` 里直接把 `sensor pad0 -> csiphy sink` 用 `media_create_pad_link()` 建好；
- `camss_subdev_notifier_complete()` 只保留 `v4l2_device_register_subdev_nodes()`。

刷 v21 后，手动上电 + bind，`media-ctl` 立刻出现：

```text
- entity 7: msm_csiphy2 (2 pads, 5 links)
	pad0: SINK
		<- "hi846 22-0020":0 [ENABLED,IMMUTABLE]
```

**v22：补 /dev/v4l-subdev***

complete 不来，subdev 设备节点也不会注册，`media-ctl -V` 报 `No such file or directory`。v22 在 bound 里追加 `v4l2_device_register_subdev_nodes(&camss->v4l2_dev)`；该函数对已有 devnode 的 subdev 会跳过，重复调用安全。

刷完后 `/dev/v4l-subdev24` 就是 hi846，能正常 `media-ctl -V`。

**v23：修 Hi846 set_format 的模式选择顺序**

`hi846_set_format()` 先用 `hi846->cur_mode`（默认 640x480）检查 4-lane 表，再选新模式；640x480 的 `reg_list_4lane.num_of_regs` 是 0，所以任何格式都返回 `-EINVAL`。

改成先 `v4l2_find_nearest_size()` 选出请求模式，再做 2/4-lane 校验。刷 v23（kernel `#58`）后：

```text
media-ctl -V '"hi846 22-0020":0[fmt:SGBRG10_1X10/1632x1224]'   -> 0
media-ctl -V '"hi846 22-0020":0[fmt:SGBRG10_1X10/1280x720]'    -> 0
```

**pGAA：SGBRG10 对应的 packed FourCC**

第一次用 `pBAA` 一直 `VIDIOC_STREAMON returned -1 (Broken pipe)`。原因是 `camss-video.c` 会把 sensor 的 mbus code 映射成 VFE 支持的 pixelformat，再和用户请求的 FourCC 比较；`MEDIA_BUS_FMT_SGBRG10_1X10` 在 `camss-vfe.c` 里映射到 `V4L2_PIX_FMT_SGBRG10P`，即 **`pGAA`**，不是 `pBAA`（`pBAA` 是 BGGR）。

换成 `pGAA` 后 STREAMON 不再立刻报错，`v4l2-ctl` 进入等帧状态。

**当前链路**

```text
hi846 22-0020 -> msm_csiphy2 -> msm_csid2 -> msm_vfe1_rdi0 -> /dev/video3
```

- 1280x720 和 1632x1224 都试过，link、format 全部 0
- STREAMON 成功，但 20–60 秒内一帧都没有，`/root/front.raw` 为 0 字节
- `dmesg` 没有 camss/hi846 报错，也没有 CSI2 包计数
- 说明现在卡在 **sensor 没有真正输出 MIPI** 或 **CSIPHY2 没有收到包**，已经不在 V4L2/media 层

**下一步排查顺序**

1. 流开着时读 `0x0100` 确认 sensor 真的在 stream（CCI 会 busy，需要先停流）
2. 用 hi846 的 test pattern，排除镜头/曝光，只看 MIPI 是否有包
3. 核对 4-lane 的 lane 顺序/极性，以及 `clock-lanes = <7>` 是否适用于 CSIPHY2
4. 24 MHz vs 25 MHz：mainline 驱动按 25 MHz 算 PLL，厂商给 24 MHz，先确认模组实际晶振
5. 若 CSIPHY2 仍无包，再考虑把前摄降到 2-lane 模式验证

### 22.19 2-lane 验证与上电时序

- 发现设备上的 `cam-front-up.sh` 里 `usleep` 不存在，所有上电延时实际为 0；已改成 `sleep 0.002/0.005/0.010`。
- 另外 `mrr_cam_front.ko` 对 GPIO153 的 VDIG 控制读回是 0，脚本走 `EGPIO` 声明（CTL 0x1240）才能把 `vdig` 拉成 1，后续前摄上电统一用脚本。
- v24 把 CSIPHY2 和 hi846 的 endpoint 都改成 2-lane，驱动日志变成 `using 2 mipi lanes`，1280x720 链路/格式/STREAMON 都成功，但依然 20 秒内 0 帧。
- 结论：不是 4-lane 接错，2-lane 也没有包；问题在 sensor 是否真正输出 MIPI，或 CSIPHY2 的物理接收。

### 22.20 真正原因：pm_runtime 返回值判断错误，sensor 从未开流

- `hi846_set_stream()` 里用的是 `if (ret) goto out;`，但 `pm_runtime_resume_and_get()` 成功且设备已 active 时返回 **1**，被当成错误直接跳出，`hi846_start_streaming()` 根本没有执行。
- camss 的 `video_start_streaming()` 只把 **负值** 当错误，所以 `VIDIOC_STREAMON` 依然返回成功，看起来像“链路好了但没帧”。
- 同一类问题还有 `__v4l2_ctrl_handler_setup()` 的 `if (ret)`；改成 `if (ret < 0)` 后 `hi846_start_streaming()` 才真正跑完。
- v28 起日志出现：
  `mrr: mode_sel=0x01 r1=0 0034=0x07 r2=0 lanes=2/4`
  说明 sensor 已经离开 standby，0x0034 bit2=1，MIPI TX 已配置。
- 但 2-lane（0/1、1/2）和 4-lane 下仍然 0 字节；CSIPHY2 的错误计数寄存器 `0xac6e0e0..ec` 全为 0，说明 **clock lane 完全没有活动**，不是数据错误。
- 结论：软件链路已全部打通，sensor 也在 streaming；剩下是 CSIPHY2 物理层/供电，重点查 VDIG 实际电压和 MCLK/clock lane。

### 22.21 突破：前摄第一帧 RAW 抓到了，问题在 CSID2/VFE1 这条“后段”而不是 sensor/CSIPHY2

- v31 上继续用原链路（csiphy2 -> csid2 -> vfe1_rdi0 -> /dev/video3）1280x720 4-lane：`SIZE=0`，`0901=0x00`、`0902=0xc319`，sensor 确实在 stream。
- 关键实验：**把 CSIPHY2 的输出改接到后摄已经验证过的 CSID0 -> VFE0 RDI0 -> /dev/video0**，其余不动（同一颗 Hi846、同一套上电脚本、同一组格式）：
  - `"msm_csiphy2":1 -> "msm_csid2":0[0]`
  - `"msm_csid2":1 -> "msm_vfe1_rdi0":0[0]`
  - `"msm_csiphy2":1 -> "msm_csid0":0[1]`
  - `"msm_csid0":1 -> "msm_vfe0_rdi0":0[1]`
  - 对 hi846 pad0 / csiphy2 pad0,1 / csid0 pad0,1 / vfe0_rdi0 pad0,1 统一设 `SGBRG10_1X10/1280x720`
  - `v4l2-ctl -d /dev/video0 --set-fmt-video=width=1280,height=720,pixelformat=pGAA --stream-mmap --stream-count=1 --stream-to=/root/front.raw`
- 结果：**EXIT=0，SIZE=1152000 = 1280×720×10bit/8，正好一帧完整 RAW10**。
  - `sha256 = df5247ddf1a484048e0b698cf5bd629e279bf20f33ea50006cc8faf04fb8344b`
  - 256 个不同灰度值、min 0 / max 255、均值 27.3，有黑电平 16 和随机噪声，是真实 sensor 数据不是全 0/全固定。
  - 已存 `out/_camtest/front-first-1280x720.raw`，按 MIPI RAW10（4 像素 + 1 字节低位）解包、2×2 平均、16..400 拉伸后生成 `out/_camtest/front-first-preview.png`（画面偏黑：无 AE，曝光/增益是驱动默认最小值）。
- 结论修正：
  1. **Hi846、CSIPHY2、MCLK/VDIG 上电、4-lane、24 MHz 全部没问题**；之前“CSIPHY2 无 clock lane 活动”的判断也是错的（CSIPHY 的 lane 中断在 `lanes_enable()` 里被全部 mask，IRQ 计数本来就不会涨）。
  2. 真正的卡点是 **CSID2 / VFE1 RDI0 这段后段通路**：同样的 sensor、同样的 PHY，换到 CSID0/VFE0 立刻出帧；CSID1 之前也不行。说明 SM8250 这版 mainline camss 里 CSID2（以及 CSID1）到 VFE1 RDI0 的配置/寄存器映射有问题，不在 sensor 侧。
  3. 这也解释了“后摄能修好前摄不行”：后摄走的是 CSID0/VFE0，是 mainline 唯一被充分验证过的一条；前摄一开始按厂商接线选了 CSID2/VFE1，正好踩在没验证过的路径上。
- 当前可用抓帧命令（前摄，单机单摄）：
  `media-ctl -d /dev/media0 -l '"msm_csiphy2":1 -> "msm_csid0":0[1]'`
  `media-ctl -d /dev/media0 -l '"msm_csid0":1 -> "msm_vfe0_rdi0":0[1]'`
  `v4l2-ctl -d /dev/video0 --set-fmt-video=width=1280,height=720,pixelformat=pGAA --stream-mmap --stream-count=1 --stream-to=/root/front.raw`
  注意：这条链路和后摄共用 CSID0/VFE0，前摄和后摄不能同时开流；要双摄并发仍需修 CSID2/VFE1。
- 下一步（软件层，不拆机）：
  1. 给 Hi846 加曝光/增益默认值或简单 AE，把画面拉亮，确认图像内容（现在太黑无法判断画面）。
  2. 单独审 CSID2/VFE1 RDI0 的 `rdi_regs`/`vfe_output_regs` 与 `csid2` 的 `vc` 配置，对照 VFE0 已工作的路径，找出 SM8250 上 VFE1 RDI0 的差异。
  3. 修好后回到厂商原定 `csiphy2 -> csid2 -> vfe1_rdi0 -> /dev/video3`，实现前后摄可并发。
- 追加验证：连续抓 3 帧，sha256 分别为 929c8272…、6f3e45d6…、67447a5a…，**每帧都不同**，说明是 sensor 实时输出的活数据，不是 DMA 静态垃圾/零缓冲。
- `test_pattern` 可控（menu 0–9，已设 2 = 100% Colour Bars），但抓到的帧均值仍 27.36、画面仍黑；说明 mainline `hi846` 的 test_pattern 写入路径可能没真正生效（或只写 0x0601 不够），待查，不影响“已出帧”的结论。

### 22.22 修正：厂商 DTS 根本没指定 CSID/ISP，“CSID2/VFE1 坏了”这个结论要降级

- 回看厂商 `docs/vendor/kona-camera-sensor-mrr.dtsi`（245–335 行），前摄 `qcom,cam-sensor1` 只写了：
  - `csiphy-sd-index = <2>`
  - `cci-device = <1>`、`cci-master = <0>`
  - MCLK2/GPIO78/GPIO153/GPIO26、`sensor-mode = <1>`
  - **没有任何 `csid` / `isp` / `vfe` 字段**。
- Qualcomm 厂商 CAM 架构里，CSIPHY→CSID→ISP 的路由不是 DTS 定的，而是 camera HAL 的 `cam_sensor_cfg`（camera XML / 模组配置）在开流时下发的。也就是说，之前“CSIPHY2 就配 CSID2→VFE1”是我们按编号自己配的，不是厂商接线。
- 用户观察：鸿蒙下也只能前摄、后摄二选一，不能同时开。这进一步说明厂商很可能把两颗 sensor 都收敛到同一个 CSID/ISP 实例，靠 HAL 切换，而不是让前摄独占 CSID2。
- 因此：
  1. `csiphy2 -> csid0 -> vfe0_rdi0 -> /dev/video0` 很可能就是厂商实际使用的那条（和后摄同一条后段），不是“绕路”。
  2. CSID2/VFE1 出不了帧，不代表硬件坏；更可能是这条路径在 SM8250 mainline 上本来就没配好/没被厂商使用，没必要为了“并发”去修它。
  3. 合理的产品形态就是：前摄和后摄共用 CSID0/VFE0，上层一次只开一颗，和鸿蒙行为一致。
- 仍需保留的事实：CSID2/VFE1 在 mainline 下确实 0 帧；但结论从“后段故障”改为“厂商未使用该路径，暂不投入”。

### 22.23 共用 CSID0/VFE0 切换实测：切到前摄仍然卡在 VFE0 之后，切换方案暂不可用

- 新增设备脚本 `/root/cam-switch.sh rear|front`：两者都只走 `csiphyX -> csid0 -> vfe0_rdi0 -> /dev/video0`，切前摄时关掉 `csiphy0->csid0`、开 `csiphy2->csid0`；切后摄反过来。格式分别设 `SBGGR10/4208x3120 pBAA` 与 `SGBRG10/1280x720 pGAA`。
- 后摄用最终驱动 `s5k3l6-w8.ko`（21.7 节产物），`skip_power` 与 `mclk_hz=24000000` 两种组合都试了；`cam-setup.sh` 能读到 chip id `0x30c6`，sensor probe 成功，probe-time 写 `0x0100` ret=0。
- 但每次 `VIDIOC_STREAMON` 都卡死，`timeout` 返回 124，`/root/rear.raw` / `/root/front.raw` 都是 0 字节。关键现象完全一致：
  - 日志只到 `mrr: walk msm_vfe0_rdi0` → `mrr: s_stream1 msm_vfe0_rdi0 ret=0`
  - 之后**没有 csid0 / csiphyX / sensor 的 walk 日志**，进程一直阻塞在内核里
  - `/proc/interrupts`：`msm_vfe0` 只有启动时 2 次，`csid0`、`csiphy0/2` 全 0
- 同一份脚本在**刚开机、媒体图全新**的状态下，前摄也复现同样的“vfe0 之后卡死”；说明不是前后摄本身，而是**运行时重新配 link + 重新 STREAMON 时，camss 在 VFE0 启动后没有继续走 pipeline**。
- 结论：共用 CSID0/VFE0 的链路选择是对的，但当前 camss 实现不支持“改 link 再开流”的切换方式；上一次前摄能出帧，是在已经跑过后摄、VFE0/IFE0 电源与状态已热的上下文里。
- 下一步（内核侧）：
  1. 在 `video_start_streaming()` 里给每个实体的 `s_stream` 前后都加日志，确认到底停在 csid0 还是 csiphy，避免现在只看到 vfe0。
  2. 检查 `ife_0_gdsc` 在冷启动时是否没有真正 on；必要时在 VFE0 `s_stream` 前显式 `pm_runtime_resume_and_get()` / 开 GDSC。
  3. 切换流程改成“先完整 stop 所有实体 → 释放 VFE → 改 link → 重新 start”，不要在 VFE 处于半启动状态时换源。

### 22.24 纠偏：厂商没有共用链路；SM8250 的 CSID2 属于 VFE Lite，只接 VFE2，不接 VFE1

- 之前的“前后摄共用 CSID0/VFE0”方向是错的，用户质疑正确。冷启动把任意一颗改到 CSID0/VFE0 都会卡在 VFE0 `s_stream` 之后，本身就说明这条不是厂商的正常拓扑。
- 查 `camss.c` 的 `csid_res_8250[]` 和 `vfe_res_8250[]`：
  - **CSID0/1** 使用 `vfe0/vfe1` 的 csid/cphy 时钟，是**全功能 VFE** 的 CSID；
  - **CSID2/3** 的时钟是 `vfe_lite_csid / vfe_lite_cphy_rx / vfe_lite / vfe_lite_ahb`，并带 `is_lite = true`；
  - VFE2/VFE3 才是 `is_lite = true` 的 **VFE Lite**，寄存器名 `vfe_lite0/1`。
- 也就是说硬件配对是：
  - 后摄：`csiphy0 -> csid0 -> vfe0_rdi0 -> /dev/video0`（全功能）
  - 前摄：`csiphy2 -> csid2 -> vfe2_rdi0 -> /dev/video6`（Lite）
  - **`csid2 -> vfe1_rdi0` 在硬件上不存在**，media graph 里那条 link 只是 camss 把 CSID/VFE 建成了 all-to-all，软件允许但硬件走不通。之前所有 0 帧都是因为这个错配。
- 按正确拓扑实测前摄：
  ```sh
  media-ctl -d /dev/media0 -l '"msm_csiphy2":1 -> "msm_csid2":0[1]'
  media-ctl -d /dev/media0 -l '"msm_csid2":1 -> "msm_vfe2_rdi0":0[1]'
  # 四段统一 SGBRG10_1X10/1280x720
  v4l2-ctl -d /dev/video6 --set-fmt-video=width=1280,height=720,pixelformat=pGAA \
           --stream-mmap --stream-count=1 --stream-to=/root/front2.raw
  ```
  结果：`rc=0`，`size=1152000`，`sha256=f3e0d299…`，均值 37.4，**前摄第一帧真正从自己的 CSID2/VFE2 Lite 出来了**。
- 结论：
  1. 前后摄各有独立后段，不存在共用 CSID；鸿蒙只能二选一是 HAL/产品策略，不代表硬件共用。
  2. 切换不需要改 link，只需要关掉当前 video 节点、开另一颗 sensor，再打开对应 `/dev/video0`（后）或 `/dev/video6`（前）。
  3. 之前“CSID2/VFE1 坏了”也作废：CSID2 是好的，错在接了 VFE1。
- 遗留：当前后摄在反复加载 `s5k3l6-w8.ko` 后出现 CCI 读 ID `-6`（MCLK 24 MHz 下 stream 前掉 ACK），属于驱动上电/时钟顺序问题，和 CSID/VFE 路径无关；后摄历史可用路径仍是 `/dev/video0`。

### 22.25 后摄 CCI 掉 ACK 的复位时序修复（2026-11-29）

- 复现：驱动 probe 成功读 ID 并写 `0x0100=0`，但 1.5 s 内再读仍 OK，随后空闲几秒到十几秒内 CCI 全 NACK；`mclk_hz=19.2/24` 都一样，`clk_summary` 里 `cam_cc_mclk0_clk` 一直 enable、24 MHz 在跑，所以不是切率、也不是 MCLK 被关。
- 关键实验：驱动 probe 之后**再执行一次 `/root/cam-setup.sh`**（它会重新拉 GPIO93 复位、重设 AVDD/DVDD/VIO），sensor 立刻恢复 ACK；随后 `s_stream` 全绿：
  - `pre-stream read id ret=0 val=0x30c6`
  - `pre-stream write 0x0100 ret=0`
  - `init table (130 regs) ret=0`
  - `mode table (4 regs) ret=0`
  - `streaming 4208x3120, hts=4896 vts=3260`
  - `s_stream1 s5k3l6 20-0010 ret=0`
- 因此 `cam-switch.sh` 的 rear 分支顺序改为：`cam-setup → insmod 驱动 → cam-setup 再来一次 → 建 link → 抓帧`。第二次 cam-setup 读 ID 会报 `Device or resource busy`（驱动占着 0x10），属预期，不影响复位恢复。
- 仍未完成：CCI/开流已 ret=0，但 `/dev/video0` 15 s 内 0 字节，`rc=124`；`fcnt` 读的是 `0x0002`（REVISION，固定 0xb0），不是帧计数器，**STUCK 是假警报**（见 §21）。下一步查 CSIPHY0 lane 配置与 sensor `0x0114` 是否一致，以及 VFE0 RDI0 是否真的收到 CSI packet。
- 本轮验证：前摄独立路径 `csid2→vfe2_rdi0→/dev/video6` 在干净重启后仍能抓到 1,152,000 B（`sha256=a9fdfd1e…`），前后摄切换脚本不会再互相改 link。

### 22.26 后摄 MCLK0 -EBUSY 的真正原因：TITAN_TOP_GDSC 没上电（2026-11-29）

- `mrr_cam_pwr` 的 `clk_prepare_enable(cam_cc_mclk0_clk)` 长期返回 `-EBUSY`，`clk_summary` 里 `cam_cc_mclk0_clk` 一直是 `enable_count=0`，也就是 **MCLK 实际没输出**；sensor 靠 I2C 仍能读 ID，但一开流就掉 CCI。
- 根因不在 prepare 计数，而在电源域：`/sys/kernel/debug/pm_genpd/pm_genpd_summary` 显示 `titan_top_gdsc off-0`、`ac6a000.camss suspended`。CAMCC 的 MCLK 分支在这个 GDSC 里，GDSC off 时 branch 必然 halt。
- 解决：先把 CAMSS runtime PM 强制常开：
  ```sh
  echo on > /sys/bus/platform/devices/ac6a000.camss/power/control
  ```
  之后 `titan_top_gdsc on`，`mrr_cam_pwr` 的 `mclk enable ret=0`，`cam_cc_mclk0_clk enable_count=1`、rate 24 MHz。
- 同时把 `mrr_cam_pwr` 增加 `clk_set_rate(mclk, 24000000)` 和 `-EBUSY` 时 balance 一次的处理；24 MHz 是 S5K3L6 初始化表的基础频率。
- 但仍未出帧：MCLK 24 MHz + GDSC on 后，probe 能读 ID，`s_stream` 仍在 `pre-stream write 0x0100` 处 `-6`。说明还有一条与 CAMSS 上电顺序相关的路径会让 sensor 在 probe 后掉 ACK，下一步需对比“CAMSS 强制 on 之前/之后 probe”的差异，不要继续盲试频率。

### 22.27 真正根因：sensor 必须在 CAMSS PHY 上电之后再复位；CCI 还会 autosuspend（2026-11-29）

回看 §21 的可用状态后逐项复现，得到两条硬结论：

1. **CCI 会 autosuspend。** 驱动在 probe 内每 100 ms 读一次 ID（`poll_n`），连续 1.5 s 全部 `ret=0`；一旦停止 I/O 约 0.4–0.7 s，`ac4f000.cci` 的 `runtime_status` 变 `suspended`，随后同样的读立刻 `-6`。因此“sensor 在 probe 后失联”大部分是 **CCI 主控休眠**，不是 sensor 掉电。给 `ac4f000.cci/power/control=on` 并在使用期间保持，就会一直 ACK（已实测）。
2. **CSIPHY0 上电会打断 sensor 的 I2C/复位状态。** 只把 CCI 强制 on、按老顺序 `vfe0 → csid0 → csiphy0 → sensor` 开流，`0x3c1e` 仍 `-6`。但如果在 CAMSS PHY 起来**之后**再对 sensor 做一次 `cam-setup.sh`（重新上电 + 复位脉冲），随后 init 表 130 条、mode 表 4 条、`0x0100=1` 全部 `ret=0`，并且 **`/dev/video0` 抓到完整 16,423,680 B 一帧**，`csid0`/`vfe0` 中断正常增长。

据此新增的可用顺序（脚本 `/root/cam-rear.sh`）：

```text
stop stream → rmmod s5k3l6 → camss/cci power=on → cam-setup
→ insmod s5k3l6-sdelay.ko skip_power=1 no_rate=1 no_diag=1 no_pm=1 stream_delay_ms=1500
→ 建链/四段 SBGGR10/4208x3120 → 后台启动 v4l2-ctl
→ 0.5 s 后再跑一次 cam-setup（此时 PHY 已上电）→ 等抓帧
```

实测（同一台设备，未重启）：

| 步骤 | 结果 |
|---|---|
| 后摄第一次 | `rc=0 size=16423680 sha256=cc64ed72…` |
| 后摄第二次 | `rc=0 size=16423680 sha256=ef46a06c…` |
| 切前摄 | `rc=0 size=1152000 sha256=c6ab6e73…` |
| 再切后摄 | `rc=0 size=16423680 sha256=8733960b…` |
| 再切前摄 | `rc=0 size=1152000 sha256=bfb42497…` |

前后摄共存、来回切换已验证。驱动侧变化：`out/_camtest/s5k3l6.c` 新增 `no_pm`（彻底关 runtime PM）、`prestream`、`poll_n`、`repulse`、`stream_delay_ms`；本轮有效组合只用 `stream_delay_ms=1500 + no_pm=1 + no_rate=1`。

坑与待办：

- `stream_delay_ms` 是临时手段，本质是“把 sensor 复位放到 PHY 上电之后”。正式版应把复位脉冲做进驱动/`power_on` 顺序，或改成 CAMSS 的 `s_stream` 回调里先 `gpiod` 复位再写表（`skip_power=1` 时当前驱动根本没申请 `reset_gpio`，所以 `repulse` 无日志）。
- CCI 必须在使用期间保持 active；正式版可在打开 `/dev/video*` 时 `pm_runtime_get` CCI，或在驱动里持有 CCI 子设备引用。
- 本轮出现 `Runtime PM usage count underflow`，是 `no_pm` 跳过 `pm_runtime_put` 但 CAMSS 仍调用导致，只影响日志，未影响出帧。
- `cam-switch.sh` 的 rear 分支仍是旧顺序（会失败），应改成调用 `/root/cam-rear.sh`。


## 22.28 统一相机切换脚本收口 + 冷启动复测（2026-11-29 12:0x）

目标：把“前后摄共存”从手动步骤变成一条命令，并把“后摄偶发 0 帧”用自动重试吃掉。

脚本收口：

- `/root/cam-rear.sh`：重写为 `attempt()` + `for t in 1 2` 重试版。每次尝试内部顺序为
  `pkill v4l2-ctl → 卸载 s5k3l6/hi846 → 关掉前摄 media link → camss/cci power=on → cam-setup → insmod v4l2-cci + s5k3l6-sdelay(skip_power=1 no_rate=1 no_diag=1 no_pm=1 stream_delay_ms=1500) → 建链/四段 SBGGR10 → 后台 v4l2-ctl → 0.5 s 后再 cam-setup`；抓到 16,423,680 B 才算成功，否则重试一次。unbind 写入加了 `[ -e ... ]` 保护，模块未加载时不再打印 `No such file or directory`。
- `/root/cam-switch.sh`：rear 分支改成 `exec /root/cam-rear.sh`（不再复制旧顺序）；front 分支在 `stop_stream` 后先 `unbind s5k3l6` + `rmmod s5k3l6`，再 `insmod /root/mrr_front_mclk.ko` 走前摄 `csiphy2 → csid2 → vfe2_rdi0 → /dev/video6`。
- 上传踩坑：串口 base64 分块上传后必须 `md5sum` 比对本地，且用 `grep` 检查关键标记（`REAR_TRY_SIZE`、`exec /root/cam-rear`）。本轮多次出现“`sh -n` 通过但设备上仍是旧文件”，只靠 `sh -n` / `SYNTAX_OK` 会误判。

实测（全部用 `sh /root/cam-switch.sh front|rear` 一条命令）：

| 轮次 | 状态 | 结果 |
|---|---|---|
| F3 | 热态切前摄 | `rc=0 size=1152000 sha256=f57ff166…` |
| R3（旧脚本） | 热态切后摄 | `rc=124 size=0`（脚本未更新，作废） |
| R4 | 前摄→后摄 | `REAR_OK_TRY=1 size=16423680 sha256=f6639724…` |
| F5 | 后摄→前摄 | `rc=0 size=1152000 sha256=230c7a29…` |
| R5 | 前摄→后摄 | `REAR_OK_TRY=1 size=16423680 sha256=f808da67…` |
| 冷启动 F6 | 重启后前摄 | `rc=0 size=1152000 sha256=eaade8c0…` |
| 冷启动 R6 | 重启后首次后摄 | `REAR_OK_TRY=1 size=16423680 sha256=7560804d…` |
| F7 | 后摄→前摄 | `rc=0 size=1152000 sha256=0b9ea7ba…` |
| R7 | 前摄→后摄 | `REAR_OK_TRY=1 size=16423680 sha256=fbf9d160…` |
| F8 / R8b | 换守护版脚本后 | 前摄 OK；后摄 `REAR_OK_TRY=1 size=16423680 sha256=b64116c3…` |

结论：冷启动、后摄→前摄→后摄多次往返，全部一次成功；自动重试已就位（本轮未真正触发第二次尝试，但失败路径已实测能进入并打印 `REAR_RETRY_n`）。

待办（未变）：

- 把“PHY 上电后复位”收进驱动正式 `power_on`/`s_stream`，去掉用户态 `sleep 0.5 + cam-setup` 的临时手段。
- CCI 保持 active 改为打开 `/dev/video*` 时 `pm_runtime_get`。
- 清理 `no_pm` 造成的 `Runtime PM usage count underflow` 日志。
- 与屏幕旋转修复一起做一次合并刷机验证。

## 22.29 屏幕实时预览（prev.sh）+ 画面异常检查（2026-11-29 12:30）

做法：把 `cam-preview2`（新写的通用版，见下）输出 RGB 帧到 stdout，用 gst `waylandsink fullscreen=true` 直接显示在平板 KDE 桌面上；屏幕内容用 `runuser -u mrr -- spectacle -b -n -o` 截图，再通过设备上的 `python3 -m http.server 8000` 拉回 PC 检查。

组件：

- `/root/cam-preview2.c` / `/root/cam-preview2`：通用 RAW10(P) 预览。参数 `<dev> <w> <h> <box 2|4> <fourcc>`，box=4 后摄 4208x3120→1052x780，box=2 前摄 1280x720→640x360；`CAM_PHASE`（后摄 1=BGGR，前摄 2=GBRG）、`CAM_FLIP`、`CAM_BLACK` 环境变量。线性域做 AE/AWB，gamma 放最后（gain→1023 截断→gamma），避免高光把中间调一起压白。
- `/root/prev.sh rear|front`：一条命令起预览。rear 复用 `cam-setup + s5k3l6-sdelay + 0.6s 后再 cam-setup`；front 复用 `mrr_front_mclk + cam-front-up + hi846 bind`，不需要二次复位。

实测：

| 项 | 结果 |
|---|---|
| 后摄预览 | 25 fps，`waylandsink` 全屏，`/tmp/sink.log` 空（无错误） |
| 前摄预览 | 82–90 fps，全屏正常 |
| 屏幕截图 | 能截到内容（spectacle 以 mrr 身份 + 完整 Wayland/DBus 环境才行，root 直跑会报 "requires KWin"） |

画面检查结论：

- **前摄画面正常**：能看到暗房间 + 右侧亮窗（窗框、窗外的弧线都清楚）。旧版 AE（gamma 域 target 0.42）会把窗口整个压成白块，改线性域 AE 后中间调出来了；但暗部有明显紫色/品红偏色和噪声（AWB r≈0.67 b≈0.62、gain≈6.2、BLACK=48 固定），属预览算法粗糙，不是 sensor 硬件问题。
- **后摄默认曝光下全黑**：`exposure=2048 lines`、`analogue_gain=1x`（寄存器 0x0202=0x0800、0x0204=0x0020 确认），房间太暗，RAW 最大只有 ~64/1023。
- **后摄调到 `exposure=3256` + `analogue_gain=16` 后能看到左侧一条过曝白光带 + 一片蓝色噪海**，说明 sensor 有感光、链路正常，只是（a）当前没有真正的 AE，（b）画面整体偏蓝（B 通道黑电平比 R/G 高，`BLACK` 单一常数不够用）。
- 后摄 `test_pattern=1`（v4l2-subdev24 的菜单控制）写入后画面仍全黑，说明这个 vendor 的 test pattern 走 0x3070=0x3D00 之外的另一套寄存器，暂未生效，待查。
- 前摄/后摄都没有帧率控制：前摄 720p 跑到 90 fps，带宽/功耗偏高，正式版要在驱动侧加 `V4L2_CID_VBLANK`/定时。

坑：

- `echo on > ac6a000.camss/power/control` 在模块已卸载/已 resume 的情况下会报 `write error: No such device`，不影响后续（脚本里是 2>/dev/null）。

待办：

- 后摄接入真正的 AE/AWB（或交给 ISP），并把黑电平改为按通道标定（R/G/B 各自 offset）。
- 前摄把 fps 降到 30。
- 后摄 test pattern 寄存器位置确认（用于脱光验证 sensor 输出是否正确）。
