#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Build a TF card containing only the bootloader and its TFTP script.
set -euo pipefail
src=$(dirname "$(realpath "$0")")
out=$(realpath "${1:-out-atk}")
ub=$(realpath "${2:-../u-boot-2026.10/out-atk}")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
test -s "$ub/flash.bin"
test "$(stat -c %s "$ub/flash.bin")" -lt $((4*1024*1024-32768))
mkdir -p "$out/tftp/imx91" "$tmp/boot"
cd "$out/tftp"
install -m 0644 "$out/arch/arm64/boot/Image" imx91/Image
install -m 0644 "$out/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dtb" imx91/
"$ub/tools/mkimage" -A arm64 -O linux -T script -C none -n 'ATK i.MX91 TFTP + NFS' \
    -d "$src/tftp.cmd" imx91/boot.scr
cp imx91/boot.scr "$tmp/boot/"
truncate -s 32M "$tmp/boot.ext4"
mkfs.ext4 -q -L ATKTFTP -O ^64bit,^metadata_csum,^orphan_file -d "$tmp/boot" "$tmp/boot.ext4"
e2fsck -fn "$tmp/boot.ext4"
debugfs -R 'cat /boot.scr' "$tmp/boot.ext4" | cmp imx91/boot.scr -
img="$tmp/atk.img"
truncate -s 36M "$img"
printf 'label: dos\nstart=8192, size=65536, type=83, bootable\n' | sfdisk --quiet "$img"
dd if="$ub/flash.bin" of="$img" bs=1024 seek=32 conv=notrunc status=none
dd if="$tmp/boot.ext4" of="$img" bs=1M seek=4 conv=notrunc status=none
gzip -nc "$img" >atk-dlimx91s-tftp.img.gz
sha256sum imx91/{Image,imx91-atk-dlimx91s.dtb,boot.scr} atk-dlimx91s-tftp.img.gz >SHA256SUMS
