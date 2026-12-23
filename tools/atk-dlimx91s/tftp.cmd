# SPDX-License-Identifier: GPL-2.0
# ATK-DLIMX91S ETH1 directly connected to the development host.
setenv ipaddr 192.168.6.200
setenv serverip 192.168.6.226
setenv netmask 255.255.255.0
setenv ethrotate no
setenv ethact eth1
setenv autostart no
setenv netretry no
setenv bootargs console=ttyLP0,115200 earlycon root=/dev/nfs ro nfsroot=${serverip}:/home/woody/imx91/rootfs,vers=3,tcp,nolock ip=${ipaddr}:${serverip}::${netmask}:atk-dlimx91s:eth1:off init=/sbin/init
echo Loading Linux from ${serverip} via TFTP
if tftpboot ${kernel_addr_r} imx91/Image; then
    if tftpboot ${fdt_addr_r} imx91/imx91-atk-dlimx91s.dtb; then
        booti ${kernel_addr_r} - ${fdt_addr_r}
    else
        echo TFTP failed for Linux DTB
    fi
else
    echo TFTP failed for Linux Image
fi
