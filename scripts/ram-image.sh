#!/usr/bin/env bash
# Called by build.sh ram after the normal zImage and DTB build.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
: "${CROSS_COMPILE:?Run bash scripts/build.sh ram}"
out="$PWD/output/ram"
boot="$PWD/output/linux/arch/arm/boot"
bb=busybox-1.36.1
archive="$PWD/sources/$bb.tar.bz2"
checksum=b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314
mkdir -p "$out" sources

echo "[ram] $bb (static ARM)"
if [[ ! -f $archive ]]; then
    curl -fsSL --retry 2 --connect-timeout 10 -o "$archive.tmp" \
        "https://sources.buildroot.net/busybox/$bb.tar.bz2"
    printf '%s  %s\n' "$checksum" "$archive.tmp" | sha256sum -c -
    mv "$archive.tmp" "$archive"
else
    printf '%s  %s\n' "$checksum" "$archive" | sha256sum -c -
fi
if [[ ! -f $out/$bb/Makefile ]]; then
    tar --no-same-owner -xjf "$archive" -C "$out"
fi
{
    make -s -C "$out/$bb" allnoconfig
    linux/scripts/kconfig/merge_config.sh -m -O "$out/$bb" \
        "$out/$bb/.config" configs/busybox-ram.config
    make -s -C "$out/$bb" oldconfig < <(yes '')
} > "$out/busybox-config.log"
export BUSYBOX="$out/$bb/busybox"
while read -r option; do
    grep -Fxq "$option" "$out/$bb/.config" || {
        echo "BusyBox missing $option" >&2
        exit 1
    }
done < configs/busybox-ram.config
make -C "$out/$bb" --no-print-directory -j"${JOBS:-12}" busybox

echo '[ram] initramfs + read-only NAND device tree'
output/linux/usr/gen_init_cpio configs/ram/initramfs.list | gzip -n -9 > "$out/initramfs.cpio.gz"
dtb="$out/ram.dtb"
cp "$boot/dts/sun8i-v3s-bingpi-m1.dtb" "$dtb"
fdtput -t s "$dtb" /chosen bootargs 'console=ttyS0,115200 rdinit=/init loglevel=7'
parts=/soc/spi@1c68000/flash@0/partitions
partitions=$(fdtget -l "$dtb" "$parts")
for part in ${partitions:?Missing NAND partitions}; do
    fdtput "$dtb" "$parts/$part" read-only
done

# Only the copy in output/ram is changed. The normal kernel DTB still uses UBIFS.
cp "$boot/zImage" "$out/zImage"
cp configs/ram/bingpi-m1.its "$out/"
# Keep each component below the next load address in the 64 MiB DRAM.
check_size() {
    local bytes
    bytes=$(stat -c %s "$1")
    if (( bytes > $2 )); then
        echo "RAM image too large for load address layout: $1" >&2
        exit 1
    fi
}
check_size "$boot/Image" $((0x41000000 - 0x40008000))
check_size "$out/zImage" $((0x41800000 - 0x41000000))
check_size "$dtb" $((0x41c00000 - 0x41800000))
check_size "$out/initramfs.cpio.gz" $((0x42000000 - 0x41c00000))
mkimage -f "$out/bingpi-m1.its" "$out/bingpi-m1-ram.itb"
check_size "$out/bingpi-m1-ram.itb" $((0x42e00000 - 0x42000000))
echo '[ram] U-Boot: loady 0x42000000 -> YMODEM output/ram/bingpi-m1-ram.itb -> iminfo 0x42000000 -> bootm 0x42000000'
