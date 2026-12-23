#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Run on the development host. Keep other boards' TFTP files untouched.
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(dirname "$(realpath "$0")")
cd "$src/../../out-atk/tftp"
if [ "$EUID" -ne 0 ]; then
    echo "Run sudo $0 on the development host." >&2
    exit 1
fi
ip -4 addr show dev eno1 | grep -q 'inet 192\.168\.6\.226/24 ' || {
    echo 'Expected 192.168.6.226/24 on eno1.' >&2
    exit 1
}
sha256sum -c SHA256SUMS
dest=/srv/tftp/imx91
test ! -L "$dest"
install -d -m 0755 "$dest"
files=(imx91/Image imx91/imx91-atk-dlimx91s.dtb imx91/boot.scr)
for f in "${files[@]}"; do
    install -m 0644 "$f" "$dest/.${f##*/}.new"
    mv -fT "$dest/.${f##*/}.new" "/srv/tftp/$f"
done
systemctl start tftpd-hpa
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for f in "${files[@]}"; do
    timeout 30 tftp -m binary 192.168.6.226 -c get "$f" "$tmp/readback"
    cmp "$f" "$tmp/readback"
    echo "TFTP OK: $f"
done
"$src/enable-nfs.sh" 192.168.6.200
