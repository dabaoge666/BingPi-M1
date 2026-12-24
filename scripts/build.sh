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

kernel66() {
    # Mainline 6.6 needs GCC >= 8.1. Prefer the host Ubuntu cross compiler.
    local cc=${LINUX66_CROSS_COMPILE:-arm-linux-gnueabihf-}
    if [[ ! -x $(command -v ${cc}gcc) ]]; then
        echo "missing ${cc}gcc for linux6.6" >&2
        exit 1
    fi
    export CROSS_COMPILE=$cc
    [[ -f linux6.6/Makefile ]] || {
        echo "missing linux6.6/; extract sources/linux-6.6.166.tar.xz first" >&2
        exit 1
    }
    install -m 0644 configs/linux6.6/bingpi_m1_defconfig \
        linux6.6/arch/arm/configs/bingpi_m1_defconfig
    install -m 0644 configs/linux6.6/sun8i-v3s-bingpi-m1.dts \
        linux6.6/arch/arm/boot/dts/allwinner/sun8i-v3s-bingpi-m1.dts
    if ! grep -q 'sun8i-v3s-bingpi-m1.dtb' linux6.6/arch/arm/boot/dts/allwinner/Makefile; then
        sed -i '/sun8i-v3s-licheepi-zero.dtb/i\\tsun8i-v3s-bingpi-m1.dtb \\' \
            linux6.6/arch/arm/boot/dts/allwinner/Makefile
    fi
    build linux6.6 bingpi_m1_defconfig
    build linux6.6 zImage allwinner/sun8i-v3s-bingpi-m1.dtb
    local zimage="$PWD/output/linux6.6/arch/arm/boot/zImage"
    local dtb="$PWD/output/linux6.6/arch/arm/boot/dts/allwinner/sun8i-v3s-bingpi-m1.dtb"
    [[ -f $zimage && -f $dtb ]] || { echo "missing linux6.6 zImage or DTB" >&2; exit 1; }
    if (( $(stat -c %s "$zimage") > 0x800000 )); then
        echo "linux6.6 zImage larger than kernel partition (8 MiB)" >&2
        exit 1
    fi
    if (( $(stat -c %s "$dtb") > 0x100000 )); then
        echo "linux6.6 DTB larger than dtb partition (1 MiB)" >&2
        exit 1
    fi
    printf '[linux6.6] %s (%s bytes)\n' "$zimage" "$(stat -c %s "$zimage")"
    printf '[linux6.6] %s (%s bytes)\n' "$dtb" "$(stat -c %s "$dtb")"
}

rootfs() {
    local cfg="$PWD/output/buildroot/.config"
    local ubi="$PWD/output/buildroot/images/rootfs.ubi"
    mkdir -p output/buildroot
    # Empty path: Buildroot looks up arm-linux-gnueabihf-gcc in PATH.
    export PATH="$PWD/toolchain/bin:$PATH"
    printf '\n[buildroot] bingpi_m1_defconfig\n'
    make --no-print-directory -C buildroot O="$PWD/output/buildroot" \
        BR2_DEFCONFIG="$PWD/configs/bingpi_m1_defconfig" defconfig
    grep -q '^BR2_TOOLCHAIN_EXTERNAL_PATH=""$' "$cfg" || \
        sed -i 's|^BR2_TOOLCHAIN_EXTERNAL_PATH=.*|BR2_TOOLCHAIN_EXTERNAL_PATH=""|' "$cfg"
    build buildroot
    [[ -f $ubi ]] || { echo "missing $ubi" >&2; exit 1; }
    if (( $(stat -c %s "$ubi") > 0x7600000 )); then
        echo "UBI image larger than rootfs partition" >&2
        exit 1
    fi
    printf '[buildroot] %s (%s bytes)\n' "$ubi" "$(stat -c %s "$ubi")"
}

case "${1:-all}" in
    linux) kernel ;;
    linux66) kernel66 ;;
    ram) kernel; bash scripts/ram-image.sh ;;
    u-boot) uboot ;;
    rootfs) rootfs ;;
    all) uboot; kernel; rootfs ;;
    *) echo "Usage: bash scripts/build.sh [u-boot|linux|linux66|ram|rootfs|all]" >&2; exit 2 ;;
esac

printf '\n编译完成，输出目录：%s/output/\n' "$PWD"
