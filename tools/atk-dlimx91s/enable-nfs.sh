#!/bin/sh
# SPDX-License-Identifier: GPL-2.0
# Run on the development host, not on the board.
set -eu
PATH=/usr/sbin:/usr/bin:/sbin:/bin
root=/home/woody/imx91/rootfs
if [ "$#" -ne 1 ]; then
    echo "Usage: sudo $0 BOARD_IPV4" >&2
    exit 1
fi
client=$(python3 - "$1" <<'END'
from ipaddress import IPv4Address
import sys
try:
    addr = IPv4Address(sys.argv[1])
except ValueError:
    sys.exit("Provide one board IPv4 address, without a prefix or wildcard")
if addr.is_multicast or addr.is_unspecified or addr.is_loopback or addr.is_reserved:
    sys.exit("Provide the board's unicast address")
print(addr)
END
)
conf=/etc/exports.d/atk-dlimx91s.exports
if [ "$(id -u)" != 0 ]; then
    echo "Run sudo $0 $client on the development host." >&2
    exit 1
fi
test -x "$root/sbin/init" && test -x "$root/etc/init.d/rcS" || exit 1
rule="$root $client(ro,sync,root_squash,no_subtree_check)"
install -d -m 0755 /etc/exports.d
if [ -e "$conf" ]; then
    if [ "$(cat "$conf")" != "$rule" ]; then
        echo "Existing $conf differs. Preserving it." >&2
        exit 1
    fi
else
    (umask 022; set -C; printf '%s\n' "$rule" >"$conf")
fi
systemctl start nfs-kernel-server
exportfs "$client:$root"
rpcinfo -t localhost nfs 3
showmount -e localhost | grep -F "$root "
