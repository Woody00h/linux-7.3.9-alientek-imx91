# ATK-DLIMX91S 通过 NFS 启动 Linux 7.3.9-atk

开发主机通过 Wi-Fi 使用 192.168.5.200，开发板只接一个有线网口，连接到同一个允许客户端互通的局域网。Linux 用 DHCP 获取地址，直接挂载 192.168.5.200:/home/woody/imx91/rootfs。内核已内建 NFSv3、TCP、DHCP、两个 MAC 及 YT8531 PHY 驱动。无需 U-Boot 的 NFS 命令。

## 主机配置

先确定板子 IP。可在原来的 RAM 启动菜单进入 Shell，确认接线网口后使用 udhcpc，或在 U-Boot 命令行执行以下命令。

```text
setenv autoload no
dhcp
printenv ipaddr ethact
```

建议给主机和开发板做 DHCP 地址保留。若 U-Boot 和 Linux 使用不同 MAC，请使用 Linux 实际得到的地址。也可从启动串口的 IP-Config 输出读取。确认地址后在开发主机内核源码目录运行以下命令，把 BOARD_IPV4 换成板子的地址。

```sh
sudo ./tools/atk-dlimx91s/enable-nfs.sh BOARD_IPV4
showmount -e localhost
```

脚本在 /etc/exports.d/atk-dlimx91s.exports 内为单台板子创建只读规则，保留 root_squash 并单独激活该路径。不改旧开发板的导出。地址变化时请核实并修改专用规则，撤销旧客户端的导出。主机地址变化时同步修改 extlinux.conf 中的 nfsroot。避免在共享目录中存放机密或私钥。

## TF 卡

- 若已使用之前的 RAM 版启动卡，只需备份并替换第一分区的 /extlinux/extlinux.conf。新文件在 out-atk/nfs/boot/extlinux/extlinux.conf。
- 新卡可将 out-atk/nfs/atk-dlimx91s-nfs.img.gz 解压后从偏移 0 写入整张备用卡，会覆盖原有数据。已含 U-Boot、Image、DTB 和备用内存系统。BOOT0 至 BOOT3 依次为 1、0、0、0，串口 115200 8N1。
- 默认选项为 NFS，第二项为 RAM。若无法挂载，请重启后在菜单中手动选择 RAM。NFS 选项不能加载之前带 /init 的 initramfs，否则可能继续使用内存根目录。
- 重新生成镜像可在内核源码根目录执行 `tools/atk-dlimx91s/mknfs-image.sh out-atk`，它依赖之前已验证的 RAM 镜像和启动文件。

## 临时手动引导

不改原卡时，在 U-Boot 运行以下命令。每次 load 都应确认成功。

```text
load mmc 1:1 0x80400000 /Image
load mmc 1:1 0x88000000 /imx91-atk-dlimx91s.dtb
setenv bootargs console=ttyLP0,115200 earlycon root=/dev/nfs ro nfsroot=192.168.5.200:/home/woody/imx91/rootfs,vers=3,tcp,nolock ip=dhcp init=/sbin/init
booti 0x80400000 - 0x88000000
```

若使用静态分配，把 ip=dhcp 替换为 `ip=板IP:192.168.5.200:192.168.5.1:255.255.255.0:atk-dlimx91s:eth0:off`，按 Linux 实际网口和局域网参数调整。板 IP 必须是已预留、未被占用的地址。

## 验证

板上运行 `awk '$2 == "/" {print}' /proc/mounts`。预期服务器路径为 192.168.5.200:/home/woody/imx91/rootfs，文件系统类型为 nfs。若停在 IP-Config，检查网线、网口和 DHCP。若出现 permission denied，核对实际客户端地址和导出列表。若超时，检查无线隔离和服务器防火墙是否允许板子访问 rpcbind、mountd 及 NFSv3 TCP。

根文件系统采用 ARM64 BusyBox 1.37.0 和 glibc 2.43，带 libgcc、libstdc++ 与 /lib/modules/7.3.9-atk。串口直接提供 root shell，仅用于可信环境调试。板上 /tmp、/run、/var 为内存盘，重启后清空。可在主机上把应用放到 /home/woody/imx91/rootfs/opt，再由板子从 /opt 执行。请勿在板子运行时删除或替换正在使用的根目录。主机和网络需持续在线。
