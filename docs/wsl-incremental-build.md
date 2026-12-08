# WSL 内核构建位置与增量编译

项目源码在 Windows 盘 `H:\matepad-linux`，在 WSL 中对应：

```text
/mnt/h/matepad-linux
```

内核源码不要放在 `/mnt/h` 下。Linux 内核存在大小写冲突文件，Windows 挂载盘
会导致 checkout 或编译异常。`scripts/env.sh` 在 WSL 中默认使用：

```text
源码：  /home/<WSL用户名>/matepad-linux-kernel
缓存：  /home/<WSL用户名>/matepad-linux-build
产物：  /mnt/h/matepad-linux/out
```

其中 `KERNEL_SRC` 是内核源码 checkout，`KBUILD_OUTPUT` 是 out-of-tree 编译
目录；后者就是增量编译缓存，不能每次删除。仓库里的 `linux/` 仅作为非 WSL
或临时环境的 fallback。

## 首次准备

在 PowerShell 查看发行版名称：

```powershell
wsl -l -v
```

进入对应发行版后：

```bash
cd /mnt/h/matepad-linux
sudo apt install -y build-essential bc bison flex libssl-dev \
  libelf-dev libdw-dev device-tree-compiler cpio rsync python3
scripts/setup-kernel.sh
```

`setup-kernel.sh` 会把内核放到 `$HOME/matepad-linux-kernel`；首次构建时
`build_kernel.sh` 会在 `$HOME/matepad-linux-build` 生成 `.config` 和中间文件。

## 增量编译

保持同一个 WSL 用户、`KERNEL_SRC` 和 `KBUILD_OUTPUT`，直接重复执行：

```bash
cd /mnt/h/matepad-linux
FEATURE_FRAGMENT=mrr-w29-stable-v2.fragment \
  scripts/build_kernel.sh
```

只改了一个驱动时，直接利用相同缓存做目标编译：

```bash
make -C "$KERNEL_SRC" O="$KBUILD_OUTPUT" ARCH=arm64 \
  CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)" \
  drivers/video/backlight/ktz8866.o \
  drivers/gpu/drm/panel/panel-auo-otm1901a.o
```

需要完整镜像时再运行 `scripts/build_kernel.sh`；它会复用已有 `.config`、
`vmlinux`、`*.o` 和 `*.dtb`，只重编受影响的目标。不要执行下面这些命令，
否则会把增量缓存清掉：

```bash
rm -rf "$KBUILD_OUTPUT"
make O="$KBUILD_OUTPUT" mrproper
```

只有切换内核基线、工具链或明确需要全量重建时，才删除
`/home/<WSL用户名>/matepad-linux-build`；源码 checkout 本身也不要重复 clone。

## 路径覆盖

如果 WSL 用户名或目录不同，可以显式覆盖，不要修改脚本里的默认值：

```bash
export KERNEL_SRC="$HOME/matepad-linux-kernel"
export KBUILD_OUTPUT="$HOME/matepad-linux-build"
export OUT=/mnt/h/matepad-linux/out
```

构建日志默认写入 `/mnt/h/matepad-linux/out/build-kernel.log`。
