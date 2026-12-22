#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export ARCH=arm CROSS_COMPILE="$PWD/toolchain/bin/arm-linux-gnueabihf-"
host="$PWD/output/host/usr"
if [[ -x $host/bin/swig ]]; then
    export PATH="$host/bin:$PATH" SWIG_LIB="$host/share/swig4.0"
fi
export PYTHONPATH="$host/lib/python3/dist-packages${PYTHONPATH:+:$PYTHONPATH}"

build() {
    local tree=$1
    shift
    printf '\n[%s] %s\n' "$tree" "${*:-默认构建目标}"
    make --no-print-directory -C "$tree" O="$PWD/output/$tree" -j"${JOBS:-12}" "$@"
}

uboot() {
    build u-boot BingPi_M1_defconfig
    build u-boot
}

kernel() {
    build linux licheepi_zero_defconfig
    linux/scripts/config --file output/linux/.config \
        -d MMC -d MTD_M25P80 -d MTD_SPI_NOR \
        -e SPI_SUN6I -e SPI_MEM -e MTD_SPI_NAND -e MTD_UBI -e UBIFS_FS \
        -e BLK_DEV_INITRD -e RD_GZIP -e BINFMT_SCRIPT -e DEVTMPFS \
        -e PROC_FS -e SYSFS -e TMPFS -e DEBUG_FS
    build linux olddefconfig
    build linux zImage sun8i-v3s-bingpi-m1.dtb
}

case "${1:-all}" in
    linux) kernel ;;
    ram) kernel; bash scripts/ram-image.sh ;;
    u-boot) uboot ;;
    all) uboot; kernel ;;
    *) echo "Usage: bash scripts/build.sh [u-boot|linux|ram|all]" >&2; exit 2 ;;
esac

printf '\n编译完成，输出目录：%s/output/\n' "$PWD"
