#!/usr/bin/env bash
# Import the BingPi SDK without relying on the encoding of its directory names.
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
mkdir -p configs scripts patches output sources vendor
tmp=$(mktemp -d .prepare.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT

import_source() {
    local dest=$1 digest=$2
    shift 2
    local archive="sources/${1##*/}"
    if [[ ! -f $archive ]]; then
        if [[ $1 == https://* ]]; then
            curl -fLSs --retry 2 -o "$tmp/archive" "$1"
        elif [[ $# == 1 && -f $1 ]]; then
            cp -- "$1" "$tmp/archive"
        else
            echo "Missing or ambiguous SDK archive for $dest" >&2
            exit 1
        fi
        printf '%s  %s\n' "$digest" "$tmp/archive" | sha256sum --check --status
        mv "$tmp/archive" "$archive"
    fi
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
    if [[ -e $dest || -L $dest ]]; then
        echo "Keeping existing $dest"
        return
    fi
    mkdir "$tmp/tree"
    case "$archive" in
        *.zip) unzip -q "$archive" -d "$tmp/tree" ;;
        *) tar --no-same-owner -xf "$archive" -C "$tmp/tree" ;;
    esac
    if [[ -f patches/$dest.patch ]]; then
        patch --batch -d "$tmp/tree"/* -p1 < "patches/$dest.patch"
    fi
    mv -T "$tmp/tree"/* "$dest"
    rmdir "$tmp/tree"
}

import_source vendor/u-boot-factory c709ff3193e8510ca7ba74e156cba605aa736883fe78efaac55f7342d923ce95 ../*/*/uboot/u-boot.tar.gz
import_source vendor/u-boot-master 5c405717f90ff8a62e7bcdc6a1f41047311790427e3cd333e20cdad583e1c0c7 ../*/uboot/u-boot-master.zip
import_source toolchain fe1cae02e0734665487b9b642171a5685a6e91416cea869bb22590f6dc7260c3 ../*/gcc-linaro-6.3.1-2017.02-x86_64_arm-linux-gnueabihf.tar.xz
import_source buildroot 95398b223a482e2936b022b7b87eab460332003e1b908ca5c3b79324d210f0ec ../*/buildroot/buildroot-2017.08.1.tar.gz
import_source linux 2bd226629ac5b66eb800e7e9ca94f08c2ee9681eb01403c3c63a56d332e759e8 ../*/linux/linux-zero-5.2.y.zip
import_source u-boot 68e065413926778e276ec3abd28bb32fa82abaa4a6898d570c1f48fbdb08bcd0 https://sources.buildroot.net/uboot/u-boot-2022.04.tar.bz2

link_config() {
    local target=$2/$1
    if [[ ! -e $target && ! -L $target ]]; then
        ln -sr "configs/$1" "$target"
    fi
}
link_config sun8i-v3s-bingpi-m1.dts linux/arch/arm/boot/dts
link_config sun8i-v3s-bingpi-m1.dts u-boot/arch/arm/dts
link_config BingPi_M1_defconfig u-boot/configs
link_config bingpi_m1_defconfig buildroot/configs

# Optional local Ubuntu build dependencies. No system installation or sudo.
for deb in sources/{swig4.0,python3-pyelftools}_*.deb; do
    if [[ -f $deb ]]; then
        dpkg-deb -x "$deb" output/host
    fi
done
if [[ -x output/host/usr/bin/swig4.0 && ! -e output/host/usr/bin/swig ]]; then
    ln -s swig4.0 output/host/usr/bin/swig
fi
