# USB3 fixed-peripheral v4

v3 在 QMP/PIPE 打开后完全失去 UDC。静态审计显示 `orientation-switch` 会使
`phy-qcom-qmp-combo` 注册 Type-C orientation notifier；本实验又关闭了
PM8150B Type-C，因此 v4 只移除该属性并给 USB3 endpoint 固定 `{1,0}` 正常方向。

其余 v3 参数保持不变：固定 peripheral、SuperSpeed、QMP USB3 PHY、PIPE
时钟、充电和 v2 initramfs。第一门槛仍是 COM27 和 UDC；未通过则不进入
role-switch 实验。
