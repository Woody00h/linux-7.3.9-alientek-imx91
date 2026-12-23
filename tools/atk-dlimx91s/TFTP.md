# ATK-DLIMX91S 有线直连启动

主机 eno1 为 192.168.6.226/24，开发板 ETH1 为 192.168.6.200/24。用网线直连，无需 DHCP 或网关。U-Boot 从 TFTP 下载 ARM64 Image 和 Linux DTB，Linux 再通过 NFSv3 TCP 只读挂载 /home/woody/imx91/rootfs。

## 主机

在开发主机运行以下命令。安装脚本只更新 /srv/tftp/imx91/ 中的三个文件，逐个通过 TFTP 回读验证，再为 192.168.6.200 单独设置 NFS 只读导出。与之前无线网络的 extlinux 配置分开使用。

```sh
cd /home/woody/imx91/linux-7.3.9
sudo ./tools/atk-dlimx91s/install-netboot.sh
```

## 直接使用目前的 U-Boot

上电打断倒计时，串口输入以下命令。脚本下载成功后才执行 source。

```text
setenv ethact eth1
setenv ethrotate no
setenv ipaddr 192.168.6.200
setenv serverip 192.168.6.226
setenv netmask 255.255.255.0
tftpboot 0x87000000 imx91/boot.scr && source 0x87000000
```

要逐步排查，可将最后一行改成以下命令，确认两个文件都下载成功再执行 booti。

```text
ping 192.168.6.226
tftpboot 0x80400000 imx91/Image
tftpboot 0x88000000 imx91/imx91-atk-dlimx91s.dtb
setenv bootargs console=ttyLP0,115200 earlycon root=/dev/nfs ro nfsroot=192.168.6.226:/home/woody/imx91/rootfs,vers=3,tcp,nolock ip=192.168.6.200:192.168.6.226::255.255.255.0:atk-dlimx91s:eth1:off init=/sbin/init
booti 0x80400000 - 0x88000000
```

## 上电自动启动

本板 U-Boot 使用 ENV_IS_NOWHERE，手动 setenv 只在本次启动有效。将 out-atk/tftp/atk-dlimx91s-tftp.img.gz 解压，从偏移 0 写到备用 TF 卡整盘。操作会覆盖原卡分区及数据。卡内仅有启动容器和 boot.scr。BOOT0 至 BOOT3 设置为 1、0、0、0。也可以将 out-atk/tftp/imx91/boot.scr 放在现有 TF 卡第一分区根目录，先备份并移开原有 extlinux/extlinux.conf、boot/extlinux/extlinux.conf 或优先级更高的 boot.scr.uimg，避免启动其他配置。

启动后在板子上用 `cat /proc/cmdline` 和 `awk '$2 == "/" {print}' /proc/mounts` 核对内核参数和根挂载。板上调试串口直接提供 root shell。TFTP 和 NFS 仅用于可信直连开发环境。

## 后续更新

重新编译内核后执行以下命令。仅变更 Image 或 DTB 时无需重写 TF 卡。修改 tftp.cmd 后，自动启动卡也要同步更新 boot.scr。

```sh
./tools/atk-dlimx91s/mktftp.sh
sudo ./tools/atk-dlimx91s/install-netboot.sh
```

如果板子改接 ETH2，请把 tftp.cmd 里的 ethact 和 ip= 字段的 eth1 改为 eth0 并重新打包。U-Boot 和 Linux 的接口名可能因探测顺序而不同。若 TFTP 成功但 Linux 等待 carrier，可用之前的 RAM 系统查看 /sys/class/net/eth*/device，ETH1 对应 428a0000，ETH2 对应 42890000，按实际 Linux 接口名调整 ip= 字段。若 NFS 返回 permission denied，检查主机 showmount -e localhost 和板子的 IP。传输超时时检查网线和主机防火墙。
