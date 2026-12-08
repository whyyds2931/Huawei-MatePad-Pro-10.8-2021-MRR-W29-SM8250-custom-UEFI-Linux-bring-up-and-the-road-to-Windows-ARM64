# USB3 fixed-peripheral v3

从已验证的 `usb-charge-safe-v2` 出发，只打开 QMP USB3 PHY、SuperSpeed
endpoint 和 PIPE 时钟路径。固定 `dr_mode = "peripheral"`，不启用
`usb-role-switch`、OTG 或 PM8150B Type-C 数据角色切换。

验收门槛：

1. DTB 必须包含双 PHY、SS endpoint、`maximum-speed = "super-speed-plus-gen2x1"`。
2. DTB 必须不含 `usb-role-switch`，且 charger/fuel-gauge 仍为 okay。
3. initramfs 必须与安全版完全一致。
4. 设备端首先确认 COM27 和充电，再确认主机链路是否进入 SuperSpeed。
5. 若 COM27 消失，立即回到 `usb-charge-safe-v2`，不继续测试 role-switch。

## 设备端结果（2026-11-19）

v3 recovery/vbmeta 刷写成功并重启，但启动后未重新枚举 COM27、fastboot 或
ADB，因此未通过第一道门槛。该结果将阻塞点收敛到 QMP USB3 PHY/PIPE 时钟
路径；不能继续启用 role-switch。下一步应重新进入 fastboot，回滚到
`usb-charge-safe-v2`，再保留 USB2/充电稳定基线。
