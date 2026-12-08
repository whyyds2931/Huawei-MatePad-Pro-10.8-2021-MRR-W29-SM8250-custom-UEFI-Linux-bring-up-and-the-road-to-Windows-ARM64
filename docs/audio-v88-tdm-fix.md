# v88 TDM AFE 修复记录

日期：2026-11-17（Asia/Shanghai）

## v87 运行态定位

v87-acf 已经证明四颗 `aw882xx_smartpa`、ACF 加载和 DAPM 拓扑都存在。运行态
通过 `TERT_TDM_RX_0 Audio Mixer MultiMedia1 = 1` 打开播放路由后，
`/dev/snd/pcmC0D0p` 的 `HW_REFINE` 和 `HW_PARAMS` 均可通过；失败点在 `PREPARE`。

串口 `dmesg` 的关键错误为：

```text
qcom-q6afe ... cmd = 0x100ef returned error = 0x2
AFE enable for port 0x9020 failed -22
q6afe-dai ... fail to start AFE port 38
ASoC error (-22): at snd_soc_dai_prepare() on TERTIARY_TDM_RX_0
```

这把阻塞点从“用户态没有播放工具”收敛为 Tertiary TDM 的 DSP AFE 配置拒绝。

## v88 代码改动

参考同平台 DBY-W09 的公开修复，加入三部分：

1. `q6afe-dai` 将设备树中的 `qcom,tdm-data-out`、`qcom,tdm-invert-sync`、
   `qcom,tdm-data-delay` 传入 TDM 配置结构；`q6afe_tdm_port_prepare()` 再将它们
   写入 AFE 参数包。
2. `q6afe` 在 TDM 端口启动前发送 group-device TDM config 和 enable，停止时禁用。
3. `TERTIARY_TDM_RX_0` 的 DTS 子节点补齐四槽、32-bit、6.144 MHz 所需的同步参数，
   避免该端口因无 DT 参数而使用全零默认值。

同时修正了诊断工具 `tools/pcm-play-raw.c`：ALSA `HW_REFINE` 需要设置 `rmask`，
`HW_PARAMS` 不能把 period/buffer 约束清零；现在工具可以正确走到 `PREPARE`，其余
错误会直接反映内核/DSP 返回值。

## 离线构建产物

- 内核增量编译：成功，`Image` 和 speaker DTB 均生成。
- recovery：`out/dualboot-mrr-w29-v88-tdm-fix/recovery-mrr-w29.img`
- recovery SHA-256：`6B533884F40E613044BB76F8FDA00512D791FF39CEF709E94871C427DE42EC4D`
- recovery vbmeta SHA-256：`FA71290AB285FB1694BB6E6FE860E11861C305D97B391037C18C425E18540D58`
- FIT kernel SHA-256：`ED1A564C2044BD599C87D66FA45D49107810F20F74D3549CEF93BD25DD2B6E03`
- FIT DTB SHA-256：`4E5B75817A75906542C04B561A9260F33A520FD9D0920BD2917E41219A5EACEF`
- FIT ramdisk SHA-256：`147C122BA6C66DC274F359303F13B4E70E218175D47905AC03F3AA0C5ACE1445`

v88 目前只完成构建和静态校验，未刷入；v87 bus-3 ACF 运行态仍保持不变，
不再进行热解绑/重绑。刷写前必须再次核对上述 hash，并保留 v84 麦克风回滚包。
