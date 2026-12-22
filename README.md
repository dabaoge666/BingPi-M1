# BingPi M1 · V3S / W25N01GV

当前阶段是交叉编译和离线验证，尚未制作根文件系统或验证实板启动。以下脚本不操作 USB 或 Flash。

## 构建

仓库已包含适配后的 U-Boot、Linux 和 Buildroot 源码。克隆时使用 `--recurse-submodules` 获取固定版本的 `xfel`，或在克隆后执行 `git submodule update --init`。

从 Git 克隆后，在主机上安装下列构建依赖，将原厂 `gcc-linaro-6.3.1-2017.02-x86_64_arm-linux-gnueabihf.tar.xz` 解压到工程根目录的 `toolchain/`（去掉外层目录，确保存在 `toolchain/bin/arm-linux-gnueabihf-gcc`），然后运行 `bash scripts/build.sh all`。无需重复打补丁。

如果本机保留完整原厂资料目录或 `sources/` 缓存，可在工程根目录执行：

```sh
bash scripts/prepare.sh
bash scripts/build.sh all
```

可以用 `bash scripts/build.sh u-boot` 或 `bash scripts/build.sh linux` 单独构建。
默认并行度为 12，可用 `JOBS=4` 调整。每次构建会重新生成 `output` 下的 `.config`。

- `sources/` 缓存原始包。首次导入优先使用缓存，否则从工程上级的原厂资料复制，并从 Buildroot 镜像下载 U-Boot 2022.04。`sources/`、`vendor/`、`toolchain/`、`output/` 均不纳入 Git。
- `vendor/` 保存两份原厂 U-Boot 2017 供参考。`toolchain/` 为 Linaro GCC 6.3.1。
- `u-boot/`、`linux/`、`buildroot/` 为工作副本。`patches/` 中的补丁只在首次解压时应用，已有目录不会被覆盖。
- `configs/` 存放 U-Boot 板级配置和两棵源码树共用的设备树。内核基于 `licheepi_zero_defconfig`，差异见 `scripts/build.sh`。
- 主机为 Ubuntu 22.04 x86_64，需 make、GCC、bison、flex、bc、Python 3 开发包、OpenSSL 开发包、SWIG、pyelftools、tar、unzip、patch 和 curl。本机缺少的 SWIG 和 pyelftools 已从 Ubuntu 包解到 `output/host/`，没有全局安装。

## 启动布局（待实板验证）

UART0 使用 PB8/PB9，115200 8N1。MMC0 禁用，PF0/PF1/PF3/PF5 用作 JTAG。USB 走 J2 外设模式。

- `0x000000`：`output/u-boot/spl/sunxi-spl.bin`，BootROM 每个 2048 字节物理页只取前 1024 字节。
- `0x020000`：`output/u-boot/u-boot.img`，SPL 按连续物理页读取并校验 CRC。当前要求引导区域无坏块，烧写前需要检查。
- `0x100000`：`output/linux/arch/arm/boot/dts/sun8i-v3s-bingpi-m1.dtb`，预留 1 MiB。
- `0x200000`：`output/linux/arch/arm/boot/zImage`，预留 8 MiB。
- `0xa00000`：剩余 118 MiB 用作 UBI，预期卷名 `rootfs`，文件系统 UBIFS。实际可用空间需扣除坏块、保留块和 UBI 开销。

**不要将 `u-boot-sunxi-with-spl.bin` 当成连续的 SPI NAND 镜像直接写入。**
原厂 Buildroot 2017.08.1 目前只验证了配置入口。下一步先通过 FEL 在 RAM 测试 U-Boot 和 `mtd list`，再准备根文件系统、检查坏块和验证 NAND 冷启动。
