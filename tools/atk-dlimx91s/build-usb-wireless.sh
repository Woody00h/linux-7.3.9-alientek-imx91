#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
alpha_wifi=${ALPHA_WIFI:-/home/woody/alpha/woody/driver/wifi}
firmware=${AIC_FIRMWARE:-$alpha_wifi/vendor/fw/aic8800DC}
alpha_commit=c8f8ba70f22da4fe2d8031e7c12fa89a00050088
cross=${CROSS_COMPILE:-aarch64-linux-gnu-}
jobs=${JOBS:-$(nproc)}
out=$repo/out-atk/usb-wireless
kernel=$out/kernel
dtb=imx91-atk-dlimx91s.dtb

if [[ ! -s "$firmware/fmacfw_patch_8800dc_u02.bin" ||
      ! -s "$firmware/fw_patch_8800dc_u02.bin" ||
      ! -s "$firmware/aic_userconfig_8800dc_2357.txt" ]]; then
    echo "Missing AIC8800DC firmware or UX3 configuration in $firmware" >&2
    exit 1
fi
for tool in "${cross}gcc" "${cross}strip" depmod pkg-config flock patch; do
    command -v "$tool" >/dev/null || { echo "Missing build tool: $tool" >&2; exit 1; }
done

mkdir -p "$out"
exec 9>"$out/build.lock"
flock 9
work=$(mktemp -d "$out/build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
alpha_repo=$(git -C "$alpha_wifi" rev-parse --show-toplevel)
git -C "$alpha_repo" archive "$alpha_commit" wifi | tar -x -C "$work"
wifi=$work/wifi
(cd "$wifi" && sha256sum -c sources/SHA256SUMS)

build_kernel=(make -C "$repo" O="$kernel" ARCH=arm64 LOCALVERSION=-usb-wireless)
if [[ -n ${LLVM:-} ]]; then
    build_kernel+=("LLVM=$LLVM")
else
    build_kernel+=("CROSS_COMPILE=$cross")
fi
"${build_kernel[@]}" atk_dlimx91s_defconfig
"$repo/scripts/config" --file "$kernel/.config" --disable LOCALVERSION_AUTO
"${build_kernel[@]}" olddefconfig
"${build_kernel[@]}" -j"$jobs" Image modules "freescale/$dtb"
release=$("${build_kernel[@]}" -s kernelrelease)
driver=$wifi/vendor/drivers/aic8800
patch -d "$driver" -p1 < "$repo/tools/atk-dlimx91s/aic8800-firmware-root.diff"
"${build_kernel[@]}" -j"$jobs" M="$driver" modules

stage=$work/rootfs
share=$stage/usr/share/imx91-usb-wireless
sbin=$stage/usr/sbin
install -d "$sbin" "$share" "$stage/lib/firmware"
"${build_kernel[@]}" INSTALL_MOD_PATH="$stage" modules_install
modules=$stage/lib/modules/$release
rm -f "$modules/build"
# The Alpha loader expects both external modules directly under extra/.
install -D -m 0644 "$driver/aic_load_fw/aic_load_fw.ko" "$modules/extra/aic_load_fw.ko"
install -D -m 0644 "$driver/aic8800_fdrv/aic8800_fdrv.ko" "$modules/extra/aic8800_fdrv.ko"
depmod -b "$stage" "$release"
cp -R "$firmware/." "$stage/lib/firmware/aic8800DC"
for db in regulatory.db regulatory.db.p7s; do
    if [[ -s /lib/firmware/$db ]]; then
        install -m 0644 "/lib/firmware/$db" "$stage/lib/firmware/"
    fi
done

# Install the Alpha utilities rebuilt against the ARM64 C library.
sysroot=$work/sysroot
export PKG_CONFIG_LIBDIR=$sysroot/lib/pkgconfig
export PKG_CONFIG_PATH=
for archive in "$wifi"/sources/*.tar.*; do
    tar -xf "$archive" -C "$work"
done
(
    cd "$work/libnl-3.11.0"
    CC="${cross}gcc" ./configure --host="$("${cross}gcc" -dumpmachine)" \
        --prefix="$sysroot" --disable-shared --enable-static --disable-cli --disable-pthreads
    make -j"$jobs" CFLAGS="-O2 -D_GNU_SOURCE -include time.h"
    make install
)
(
    cd "$work/libusb-1.0.29"
    CC="${cross}gcc" ./configure --host="$("${cross}gcc" -dumpmachine)" \
        --prefix="$sysroot" --disable-shared --enable-static --disable-udev
    make -j"$jobs"
    make install
)
(
    cd "$work/usb-modeswitch-2.6.1"
    make usb_modeswitch CC="${cross}gcc" CFLAGS="-O2 -std=gnu11" LDFLAGS=-static \
        LIBS="$(pkg-config --static --cflags --libs libusb-1.0)"
    install -m 0755 usb_modeswitch "$sbin/"
)
(
    cd "$work/wpa_supplicant-2.11/wpa_supplicant"
    cp "$wifi/wpa.config" .config
    make -j"$jobs" CC="${cross}gcc -std=gnu11" LDFLAGS="-static -L$sysroot/lib" \
        wpa_supplicant wpa_cli wpa_passphrase
    install -m 0755 wpa_supplicant wpa_cli wpa_passphrase "$sbin/"
)
"${cross}strip" "$sbin"/wpa_* "$sbin/usb_modeswitch"

install -m 0755 "$wifi"/wifi-{load,dhcp,diag}.sh "$sbin/"
# udhcpc only needs the board hostname that rcS has already set.
sed 's/-x hostname:alpha-imx6ull/-x "hostname:$(hostname)"/' \
    "$wifi/wifi-connect.sh" > "$sbin/wifi-connect.sh"
chmod 0755 "$sbin/wifi-connect.sh"
install -m 0644 "$wifi/wpa_supplicant.conf.example" "$share/"
install -m 0644 "$wifi/vendor/LICENSE" "$share/driver-LICENSE"
for tool in libnl-3.11.0 libusb-1.0.29 usb-modeswitch-2.6.1 wpa_supplicant-2.11; do
    install -m 0644 "$work/$tool/COPYING" "$share/$tool-COPYING"
done
printf '%s\n' "$release" > "$share/kernel.release"

# Stage the image and its matching modules together.
deploy=$work/deploy
install -d "$deploy"
install -m 0644 "$kernel/arch/arm64/boot/Image" "$deploy/"
install -m 0644 "$kernel/arch/arm64/boot/dts/freescale/$dtb" "$deploy/"
tar -czf "$deploy/rootfs-overlay.tar.gz" -C "$stage" lib usr
(cd "$deploy" && sha256sum Image "$dtb" rootfs-overlay.tar.gz > SHA256SUMS)
install -d "$out/deploy"
cp "$deploy"/{Image,"$dtb",rootfs-overlay.tar.gz,SHA256SUMS} "$out/deploy/"
printf 'Built %s in %s/deploy\n' "$release" "$out"
