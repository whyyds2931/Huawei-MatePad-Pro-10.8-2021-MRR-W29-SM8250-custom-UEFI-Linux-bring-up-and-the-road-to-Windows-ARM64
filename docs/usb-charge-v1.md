# USB / charging follow-up v1

基线是 `out/bt-a2dp-experiment-v2`，该目录及其回滚镜像未被覆盖。

## 变更

- 新增 `CONFIG_CHARGER_QCOM_SMB5=y`；`BATTERY_QCOM_FG=y` 等原配置保持不变。
- 新 DTS 层重新启用 `pm8150b_charger`、`pm8150b_fg`、`pm8150b_vbus` 和
  `pm8150b_typec`。
- 恢复 DWC3 `usb-role-switch`、OTG、HS/SS endpoint graph 与 QMP USB3 PHY。
- 删除仅用于诊断 USB2 的 `qcom,select-utmi-as-pipe-clk` 覆盖。
- 音频、麦克风、蓝牙、Wi‑Fi、传感器和 initramfs 均从 v2 继承。

## 构建验收

- 增量 `Image` 和目标 DTB 编译成功；vmlinux MODPOST 无错误。
- 最终 DTB 中 charger、fuel-gauge、Type-C 均为 `status = "okay"`，DWC3 为
  `dr_mode = "otg"` 且带 `usb-role-switch` 和双 PHY。
- 最终 DTB 不含 `qcom,select-utmi-as-pipe-clk`。
- `initramfs-usb-charge-v1.img` 与 v2 initramfs SHA-256 完全一致。
- 仅相对 v2 内核配置增加 `CONFIG_CHARGER_QCOM_SMB5=y`。

## 产物与回滚

产物在 `out/usb-charge-v1/`，尚未刷机或重启。出现 USB/充电异常时，使用
`out/bt-a2dp-experiment-v2/recovery-bt-a2dp-experiment.img` 与对应 vbmeta
恢复 v2。
