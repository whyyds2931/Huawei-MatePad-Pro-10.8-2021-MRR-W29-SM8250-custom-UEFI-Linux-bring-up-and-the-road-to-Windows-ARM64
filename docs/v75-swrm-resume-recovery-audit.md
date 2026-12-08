# v75 SoundWire resume recovery audit

日期：2026-11-17

## 目标

为 MRR-W29 的 SoundWire runtime-resume 失败提供一个单变量候选修复。v73b 已完成 QRTR/PDR/APR/ADSP、AFE vote、双 master、WCD938x 枚举、ALSA card 和 PCM `open()`/`HW_REFINE()`；当前失败仍集中在 `hw_params` 前后的 runtime resume：

```text
swrm_wait_for_frame_gen_enabled: link status not disconnected
link failed to connect
swrm_wait_for_wr_fifo_avail err write overflow
```

寄存器审计已排除 FIFO 深度、配置寄存器丢失和单纯 FIFO 容量不足。失败与成功快照几乎一致，失败发生在 resume 起帧窗口；v74f 在 `hclk` 使能后增加 1 ms 仍未通过。

## 候选改动

补丁：`patches/diag/0019-swrm-resume-recovery-v75.patch`

只改 `linux/drivers/soundwire/qcom.c` 的 `swrm_runtime_resume()` 分支 B（支持 clock-stop 的链路）：

1. 保存第一次 `swrm_wait_for_frame_gen_enabled()` 的结果。
2. 第一次失败时写一次 `SWRM_COMP_SW_RESET`，等待 100–105 µs，调用现有 `qcom_swrm_init()`，然后再轮询一次。
3. 第二次仍失败则返回 `-EIO`，不让 PM core 或 PCM 路径继续使用未启动的链路。

正常首次成功路径、`clock_stop_not_supported` 分支、DTS、IRQ 触发类型和 macro/WCD938x 驱动均未改动。恢复最多执行一次，不会形成无界重试。

## 离线验证

- `git -C linux apply --check patches/diag/0019-swrm-resume-recovery-v75.patch`：通过。
- 使用 `out/candidate-v73b-mrr-kona/kernel.config`，在 WSL 以 `ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-` 编译：

  ```text
  make O=out/candidate-v73b-mrr-kona -j2 drivers/soundwire/qcom.o
  ```

  结果：`drivers/soundwire/qcom.o` 成功生成，无编译错误或新增警告。

- 随后完成完整 `Image` 构建，产物已保存到 `out/candidate-v75-swrm-recovery/`；该目录包含 `Image-mrr-w29`、压缩镜像、原 v73b 回滚所需的配置、DTB、补丁和 `SHA256SUMS`。

- `linux/drivers/soundwire/qcom.c` 工作树已恢复到基线；候选内容由补丁文件保存，便于回滚和复现。

## 硬件判定标准

## 刷写与硬件验证

2026-11-17 已将 v75 recovery FIT 刷入序列号 `UDT6R21714000933`：

- `recovery-mrr-w29.img`：SHA256 `f959eaafab513f0de2eec53a801a5ca5eabc8a47acacf9a842770fdb69427d2f`
- `recovery_vbmeta-mrr-w29-unlocked.img`：SHA256 `fa71290ab285fb1694bb6e6fe860e11861c305d97b391037c18c425e18540d58`
- 两个 fastboot 分区均返回 `OKAY`，随后设备成功启动 v75 内核。

按预先约定执行 8 次真实 suspend→resume 周期：每轮开始为 `suspended`，写入 `power/control=on` 后为 `active`，再恢复 `auto` 并回到 `suspended`；8/8 轮 `LF_DELTA=0`。最终 `runtime_status=suspended`，`link failed to connect` 累计为 0。按该判据，v75 候选通过，当前不需要回滚。

