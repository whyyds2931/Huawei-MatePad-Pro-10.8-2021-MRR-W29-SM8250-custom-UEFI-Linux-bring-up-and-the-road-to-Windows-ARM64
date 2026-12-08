# RT8555 双路同步候选验证（2026-11-25）

基线为 `v23-audio2`，候选包为 `out/arch-flash-arch-disp-v23-rt8555-dual-sync6/`。

实机串口证据：

* 内核版本为 `7.2.0-g9814fb2a88ea-dirty`；模块 vermagic 完全匹配。
* `mrr_rt8555` 注册成功，日志为 `paired RT8555 backlight registered`。
* 初始 sysfs 亮度为 528、上限 910；两路芯片在启动时亮度可能不同。
* root 写入 37 后，I²C-11 和 I²C-2 的 0x04/0x05 均读回 `0x25/0x00`。
* root 写入 74 后，两路均读回 `0x4a/0x00`。

修复点：

1. 使用 TLMM 全局 GPIO 映射 `546 + 10 = 556` 和 `546 + 154 = 700`，并拉高两路使能。
2. 重新应用原厂 RT8555 初始化和 0x08=0x70 动态调光配置。
3. 允许两路启动亮度不一致，由一次亮度更新同时覆盖两颗芯片并分别校验。
4. 旧音频模块闭包未自动加载；当前内建音频栈仍在运行。更正：封存 ramdisk 内的 `load-v90-audio` 没有实验 guard，不能把源码侧 guard 当作已装机。后续音频修复与实际 DTB 差异见 `audio-dual-sync6-primary-result.md`。

当前刷写只涉及 recovery/recovery_vbmeta，普通 `fastboot reboot recovery` 启动；v23-audio2 镜像仍可直接回滚。
