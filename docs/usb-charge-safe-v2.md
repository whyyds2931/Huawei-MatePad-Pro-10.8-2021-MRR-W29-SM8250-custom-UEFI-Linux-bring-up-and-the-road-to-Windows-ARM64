# USB/充电保守修复版 v2

基于 `out/bt-a2dp-experiment-v2` 重新制作，目标是恢复可枚举 USB 和充电，
不再把 USB2 gadget 路径与 USB3/Type-C role-switch 同时改动。

## 保留

- DWC3 `dr_mode = "peripheral"`
- `maximum-speed = "high-speed"`
- `qcom,select-utmi-as-pipe-clk`
- `CONFIG_USB_G_SERIAL=y` 及 v2 原始 initramfs
- 音频、蓝牙、Wi‑Fi、传感器配置

## 新增

- `CONFIG_CHARGER_QCOM_SMB5=y`
- PM8150B charger、fuel-gauge、VBUS 节点启用
- fuel-gauge 恢复对 charger 的 `power-supplies` 依赖

## 明确不启用

- `usb-role-switch`
- OTG
- QMP USB3 PHY
- SuperSpeed endpoint graph
- PM8150B Type-C 数据角色切换

## 验收

- Image 和目标 DTB 增量编译成功。
- vmlinux MODPOST 无错误。
- 最终 DTB 确认包含固定 USB2 peripheral/high-speed 与 UTMI 旁路。
- 最终 DTB 不含 `usb-role-switch`。
- initramfs 与 v2 SHA-256 完全一致。
- 内核配置相对 v2 仅增加 `CONFIG_CHARGER_QCOM_SMB5=y`。

产物位于 `out/usb-charge-safe-v2/`。

## 设备端验证（2026-11-19）

已刷入并重启验证成功：

- 主机重新枚举 `COM27`。
- `/sys/class/udc/dwc3-gadget/uevent` 显示 `USB_UDC_DRIVER=g_serial`。
- `pm8150b-charger`：`STATUS=Charging`、`ONLINE=1`、`HEALTH=Good`、
  `CHARGING_ENABLED=1`。
- `qcom-battery`：`STATUS=Charging`、`PRESENT=1`、容量 75%、温度 27°C。
- 原始串口日志：`logs/usb-charge-safe-v2-runtime-20261119.txt.raw`。

因此本版确认恢复了 USB2 数据/串口和基础充电。USB3、OTG、Type-C 数据角色
切换仍保持关闭，后续应单独实验。
