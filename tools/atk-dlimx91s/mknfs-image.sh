#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Reuse the bootloader and partition table from the verified RAM image.
set -euo pipefail
src=$(dirname "$(realpath "$0")")
cd "${1:-out-atk}"
sha256sum -c SHA256SUMS
mkdir -p nfs/boot/extlinux
cp boot/{Image,imx91-atk-dlimx91s.dtb,initramfs.cpio.gz} nfs/boot/
cp "$src/extlinux-nfs.conf" nfs/boot/extlinux/extlinux.conf
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gzip -dc atk-dlimx91s.img.gz >"$tmp/base.img"
sfdisk --json "$tmp/base.img" | python3 -c '
import sys,json
p=json.load(sys.stdin)["partitiontable"]["partitions"]
if len(p)!=1 or p[0]["start"]!=8192 or p[0]["size"]!=131072:
    sys.exit("Unexpected TF card layout")'
truncate -s 64M "$tmp/part.ext4"
mkfs.ext4 -q -L ATKBOOT -O ^64bit,^metadata_csum,^orphan_file -d nfs/boot "$tmp/part.ext4"
e2fsck -fn "$tmp/part.ext4"
dd if="$tmp/part.ext4" of="$tmp/base.img" bs=1M seek=4 conv=notrunc status=none
gzip -nc "$tmp/base.img" >nfs/atk-dlimx91s-nfs.img.gz
cd nfs
sha256sum atk-dlimx91s-nfs.img.gz boot/{Image,*.dtb,initramfs.cpio.gz} \
    boot/extlinux/extlinux.conf >SHA256SUMS
