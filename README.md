# BingPi M1 · V3S / W25N01GV

实板已验证 W25N01GV 冷启动到 U-Boot 2022.04、Linux 5.2，以及 Buildroot 生成的 UBIFS 根文件系统。串口 `ttyS0` 可进入 BusyBox 登录。以下构建脚本不操作开发板。

## 构建

仓库已包含适配后的 U-Boot、Linux 和 Buildroot 源码。克隆时使用 `--recurse-submodules` 获取固定版本的 `xfel`，或在克隆后执行 `git submodule update --init`。

从 Git 克隆后，在主机上安装下列构建依赖，将原厂 `gcc-linaro-6.3.1-2017.02-x86_64_arm-linux-gnueabihf.tar.xz` 解压到工程根目录的 `toolchain/`（去掉外层目录，确保存在 `toolchain/bin/arm-linux-gnueabihf-gcc`），然后运行 `bash scripts/build.sh all`。无需重复打补丁。

如果本机保留完整原厂资料目录或 `sources/` 缓存，可在工程根目录执行：

```sh
bash scripts/prepare.sh
bash scripts/build.sh all
```

可以用 `bash scripts/build.sh u-boot`、`linux` 或 `rootfs` 单独构建。
默认并行度为 12，可用 `JOBS=4` 调整。每次构建会重新生成 `output` 下的 `.config`。

主线 Linux 6.6.166 放在 `linux6.6/`，与原来的 5.2 树分开。源码包缓存在 `sources/linux-6.6.166.tar.xz`。若目录不存在：

```sh
mkdir linux6.6
tar --no-same-owner -xf sources/linux-6.6.166.tar.xz -C linux6.6 --strip-components=1
```

它需要 GCC 8.1 及以上，构建脚本默认使用主机上的 `arm-linux-gnueabihf-gcc`，不要用 `toolchain/` 里的 Linaro 6.3.1。执行：

```sh
bash scripts/build.sh linux66
```

产物是 `output/linux6.6/arch/arm/boot/zImage` 和 `output/linux6.6/arch/arm/boot/dts/allwinner/sun8i-v3s-bingpi-m1.dtb`。U-Boot 仍从 NAND 的 `0x200000` 和 `0x100000` 加载这两份文件。

`bash scripts/build.sh rootfs` 用工程内 Linaro 工具链构建 BusyBox 根文件系统，并按实板 UBI 参数生成 `output/buildroot/images/rootfs.ubi`：页 2 KiB、块 128 KiB、LEB 126976 字节、卷名 `rootfs`。首次构建会下载 Buildroot 软件包到已忽略的 `sources/buildroot/`。

- `sources/` 缓存原始包。首次导入优先使用缓存，否则从工程上级的原厂资料复制，并从 Buildroot 镜像下载 U-Boot 2022.04。`sources/`、`vendor/`、`toolchain/`、`output/` 均不纳入 Git。
- `vendor/` 保存两份原厂 U-Boot 2017 供参考。`toolchain/` 为 Linaro GCC 6.3.1。
- `u-boot/`、`linux/`、`linux6.6/`、`buildroot/` 为工作副本。`patches/` 中的补丁只在首次解压时应用，已有目录不会被覆盖。
- `configs/` 存放 U-Boot 板级配置和设备树。5.2 内核基于 `licheepi_zero_defconfig`，差异见 `scripts/build.sh`。6.6 使用 `configs/linux6.6/bingpi_m1_defconfig`。
- 主机为 Ubuntu 22.04 x86_64，需 make、GCC、bison、flex、bc、Python 3 开发包、OpenSSL 开发包、SWIG、pyelftools、tar、unzip、patch 和 curl。本机缺少的 SWIG 和 pyelftools 已从 Ubuntu 包解到 `output/host/`，没有全局安装。

## 从 U-Boot 临时启动 Linux（不烧写）

在构建主机安装 `u-boot-tools`、`device-tree-compiler`、`bzip2` 和 `gzip`，然后执行：

```sh
bash scripts/build.sh ram
```

首次构建会下载 BusyBox 1.36.1 并校验 SHA-256。离线构建可事先放好 `sources/busybox-1.36.1.tar.bz2`。输出 `output/ram/bingpi-m1-ram.itb` 包含内核、测试设备树和最小根文件系统。仅测试设备树将全部四个 MTD 分区设为只读，启动时不挂接 UBI。

1. 将 `.itb` 文件复制到连接串口的电脑。UART0 设置为 115200 8N1、无流控，上电按空格打断自动启动。若已出现 `zimage: Bad magic!` 且停在 `=>`，可直接继续。
2. 在 `=>` 输入 `loady 0x42000000`。看到等待接收的提示后，在串口软件中选择 **YMODEM 发送文件**，发送上述 `.itb`（约 4.6 MiB，通常需 7–9 分钟）。
3. 等待返回 `=>`，运行 `iminfo 0x42000000`。确认 kernel、fdt、ramdisk 三项校验均通过再执行：

```text
setenv bootargs console=ttyS0,115200 rdinit=/init loglevel=7
bootm 0x42000000
```

不要执行 `saveenv`。启动后自动运行 `board-check`，进入 `bingpi-ram#` 后也可再次执行。核对串口日志：

- 内核识别 64 MiB 内存，`MemTotal` 会扣除内核和保留内存。PF0/PF1/PF3/PF5 应显示为 `jtag`；这不代表 J-Link 已经连通。
- `/proc/mtd` 依次列出 `bootloader`、`dtb`、`kernel`、`rootfs`，全部只读。对照 U-Boot 的 `mtd bad spi-nand0` 检查坏块数，本板此前为 0。若出现 `BBM read error`，表示标记读取失败，坏块统计不完整。
- `U-Boot magic: 27051956` 表示从 NAND 偏移 `0x20000` 读到了预期的镜像头，不是整份镜像的校验结果。

执行 `reboot -f` 或断电重启即可回到 NAND 中的 U-Boot。RAM 中的文件不会保留。正式启动从 NAND 加载 DTB、`zImage` 和 `ubi0:rootfs`。

## NAND 启动布局

UART0 使用 PB8/PB9，115200 8N1。MMC0 禁用，PF0/PF1/PF3/PF5 用作 JTAG。USB 走 J2 外设模式。

- `0x000000`：`output/u-boot/spl/sunxi-spl.bin`，BootROM 每个 2048 字节物理页只取前 1024 字节。
- `0x020000`：`output/u-boot/u-boot.img`，SPL 按连续物理页读取并校验 CRC。当前要求引导区域无坏块，烧写前需要检查。
- `0x100000`：`output/linux/arch/arm/boot/dts/sun8i-v3s-bingpi-m1.dtb`，预留 1 MiB。
- `0x200000`：`output/linux/arch/arm/boot/zImage`，预留 8 MiB。
- `0xa00000`：剩余 118 MiB 用作 UBI，预期卷名 `rootfs`，文件系统 UBIFS。实际可用空间需扣除坏块、保留块和 UBI 开销。

**不要将 `u-boot-sunxi-with-spl.bin` 当成连续的 SPI NAND 镜像直接写入。**
RAM 测试用的 `.itb` 也不能直接写入 `kernel` 分区；正式启动命令使用 `bootz` 加载独立的 zImage 和 DTB。
UBI 镜像写到 `0xa00000`，文件是 `output/buildroot/images/rootfs.ubi`。
SPL 用 `xfel spinand splwrite 1024` 写到 `0x0`，并放在其余镜像之后写入。
