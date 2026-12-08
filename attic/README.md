# attic/ — 从根目录收下来的散落物

> 状态：历史（2026-12-08 整理）
> 这里的东西**没有删**，只是从根目录挪开，让根目录只留下"项目本体"。要用哪个，`mv` 回去即可。

## root-oneoff-scripts/（25 个）

根目录散落的一次性脚本：`build-v58*.sh`、`build-stable-v1*`、`check-*.sh`、`inspect-*.sh`、
`list-*.sh`、`package-v58.sh`、`run-stable-v1.sh`、`read-menu.sh`、`scanlog.py`、
`.tmp_compare.sh`、`.tmpgrep.sh`、`size-radio-tools.sh`。

都是 Alpine / stable-v1 时代（已被 Arch 主线取代）零散跑过的动作，等价流程在
`scripts/` 里有正式版本。文档侧对应 `docs/INDEX.md` §1 家族 L。

## root-artifacts/（6 项）

| 文件 | 是什么 |
| --- | --- |
| `Image-mrr-w29` (53 MB) | 早先直接落在根目录的内核镜像副本；正式产物在 `out/`，最终版本在 `release/` |
| `boot-uefi-v2.img` (8 MB) | UEFI 线剥离前的 boot 镜像副本，见 `docs/uefi-line-standalone.md` |
| `mrr-w29-esp.img` (67 MB) | 根目录的 ESP 副本；`scripts/pack-esp.sh` 默认输出到 `out/` |
| `init` (2.7 KB) | 手搓 initramfs 时的 `/init` 草稿；`scripts/make-initramfs.sh` 自带生成逻辑，不读这个文件 |
| `sm8250-huawei-mrr-w29-gpu-audio.dtb` | 编译产物散落在根目录的一份；正式 DT 源在 `dts/` |
| `node-v22.23.4-win-x64.zip` | 临时下载的 Node 运行时，和本项目构建无关 |

## diag-scratch/（25 项）

`.tmp-*` 系列的串口 / GPIO / I2C / 背光 / 登录诊断脚本和目录，以及 `.tmp-mesa`、
`.tmp-vendor`、`.tmp-fastboot`、`.tmp-v75-fakegit` 四个试验目录。

它们产出的结论都已写进 `docs/`（`uefi-port-notes.md`、`display-panel-otm1901a-verified.md`、
`i2c-touch-bus-400k-20261126.md` 等），本身是当时的临时脚手架。

## misc/（4 项）

| 文件 | 是什么 |
| --- | --- |
| `]"` | 0 字节，误操作产生的文件名垃圾 |
| `e801a2c0…` / `eb43e3e3…` | 各 44 字节，内容是 `out\desktop-v3\desktop-image.expected.sha256` 这行文本，不是真有意义的哈希文件 |
| `log.txt` | 一次 EDL 刷机时重定向的 loader 输出（1.3 KB） |

## 没动的东西

- `bin/ etc/ usr/ sbin/ lib/ var/ run/ media/ odm/ vendor/ dev/ proc/ sys/ mnt/ opt/ srv/ root/ home/ tmp/`
  —— 这是**真机 root 的暂存树**，不是误解压的垃圾：`bin/` 里有 `gt7382-read-id`、
  `hexagonrpcd`、`mrr-mount-desktop` 等设备端二进制，`etc/systemd/system/mrr-touch.service`
  11-27 还在改，`scripts/build-stable-v1.sh` 直接读 `$ROOT/bin`、`$ROOT/usr`。
- `tmp/` —— 1.5 GB 的真机素材（`stock-odm.img` 616 MB、`stock-vendor.img` 918 MB、
  `hexagonrpc-build-*`、`pcm-play-*`），属于不可再生的原厂 dump，原位保留。
- `out/ logs/ .scratch/ linux/ build/ tools/ flash-kit-20261129/ port/ rea-install/ uboot/`
  —— 构建现场与证据，按约定原位保留。
