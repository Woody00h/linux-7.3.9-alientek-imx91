#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Build a diagnostic RAM filesystem and a TF image without accessing disks.
set -euo pipefail
if [ "$#" -ne 3 ]; then
	echo "Usage: $0 kernel-output arm64-busybox flash.bin" >&2
	exit 1
fi
out=$(realpath "$1")
busybox=$(realpath "$2")
flash=$(realpath "$3")
src=$(dirname "$(realpath "$0")")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
file "$busybox" | grep -Eq 'ARM aarch64.*static(ally linked|-pie linked)'
[ -s "$flash" ] && [ "$(stat -c %s "$flash")" -le $((4*1024*1024-32768)) ] || {
	echo "Invalid bootloader size" >&2
	exit 1
}
cd "$tmp"
mkdir -p boot/extlinux
cp "$out/arch/arm64/boot/Image" "$out/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dtb" boot/
cp "$src/extlinux.conf" boot/extlinux/
cp "$busybox" busybox
cp "$src/init" "$src/udhcpc.script" .
cat >manifest <<'END'
dir /bin 755 0 0
dir /dev 755 0 0
dir /etc 755 0 0
dir /mnt 755 0 0
dir /proc 555 0 0
dir /sys 555 0 0
dir /tmp 1777 0 0
nod /dev/console 600 0 0 c 5 1
nod /dev/null 666 0 0 c 1 3
file /bin/busybox busybox 755 0 0
slink /bin/sh busybox 777 0 0
file /init init 755 0 0
file /etc/udhcpc.script udhcpc.script 755 0 0
END
"$out/usr/gen_init_cpio" manifest | gzip -9n >boot/initramfs.cpio.gz

# Leave 4 MiB for the MBR and the i.MX91 boot container.
truncate -s 64M boot.ext4
mkfs.ext4 -q -L ATKBOOT -O ^64bit,^metadata_csum,^orphan_file -d ./boot boot.ext4
img=atk-dlimx91s.img
truncate -s 68M "$img"
printf 'label: dos\nstart=8192, size=131072, type=83, bootable\n' | sfdisk --quiet "$img"
dd if="$flash" of="$img" bs=1024 seek=32 conv=notrunc status=none
dd if=boot.ext4 of="$img" bs=1M seek=4 conv=notrunc status=none
gzip -n "$img"
mkdir -p "$out/boot/extlinux"
cp boot/{Image,*.dtb,initramfs.cpio.gz} "$out/boot/"
cp boot/extlinux/extlinux.conf "$out/boot/extlinux/"
cp "$img.gz" "$out/"
cd "$out"
sha256sum "$img.gz" boot/{Image,imx91-atk-dlimx91s.dtb,initramfs.cpio.gz} \
	boot/extlinux/extlinux.conf >SHA256SUMS
