# 正点原子 ATK-DLIMX91S V1.1 的 Linux 7.3.9 启动包

适配 ATK-CLIMX91S 核心板 1 GiB LPDDR4、8 GB eMMC 版本。使用相邻目录 U-Boot 2026.10 的板级环境和 flash.bin。仅供本地调试，串口直接进入 root shell，文件保存在内存中，重启丢失。不会自动挂载或写入 eMMC。512 MiB 版本需要单独核实 DDR 参数和内存范围。

## 从备用 TF 卡启动

1. 在 out-atk 目录执行 `sha256sum -c SHA256SUMS`。解压 atk-dlimx91s.img.gz 后，用镜像写入工具将 .img 从 **偏移 0** 写入备用 TF 卡整盘。此操作会覆盖卡上原有的分区表和数据。请核对目标设备并提前备份。镜像内已包含 32 KiB 处的 flash.bin 和从 4 MiB 开始的 64 MiB ext4 分区。
2. 如果已有可启动昨天 U-Boot 的 TF 卡和可读的 FAT/ext4 第一分区，可备份旧启动文件后，仅将 out-atk/boot/ **里面的内容** 复制到分区根目录，保留 extlinux 子目录。无需重写 flash.bin。没有分区、只写过 flash.bin 的卡建议使用上面的整卡镜像。
3. 断电插卡，按 BOOT0、BOOT1、BOOT2、BOOT3 顺序拨为 **1、0、0、0**。调试串口使用 CH343G，115200 8N1，无流控，确认跳线连接。上电等待 U-Boot 的 bootflow 自动加载 extlinux/extlinux.conf。
4. 预期看到 Linux 版本、板名、分区和网络接口列表以及 shell 提示符。若停在 U-Boot，先用 `mmc dev 1`、`part list mmc 1` 和 `ls mmc 1:1 /` 检查文件，再逐条执行以下命令。任何一步加载失败都应先排查文件和分区。

```text
load mmc 1:1 0x80400000 /Image
load mmc 1:1 0x88000000 /imx91-atk-dlimx91s.dtb
load mmc 1:1 0x90000000 /initramfs.cpio.gz
setenv bootargs console=ttyLP0,115200 earlycon rdinit=/init
booti 0x80400000 0x90000000:${filesize} 0x88000000
```

如果停在 Starting kernel，保留从上电开始的串口日志，检查加载的 DTB、三个文件大小、串口及 U-Boot 的 bdinfo。若在 SPL 阶段失败，优先核查核心板型号和 DDR 初始化。DDR 时序及 PMIC 初始状态沿用昨天的启动链，内核不改写参考板的 PMIC 配置。

## 上板检查

```sh
uname -a
cat /proc/device-tree/model; echo
cat /proc/partitions
dmesg | grep -Ei 'mmc|ethernet|stmmac|fec|motorcomm|usb|fail|error|defer'
cat /sys/class/thermal/thermal_zone*/temp
cat /sys/class/rtc/rtc0/date
echo 1 > /sys/class/leds/red/brightness
echo 0 > /sys/class/leds/red/brightness
cat /proc/bus/input/devices
ls /sys/bus/iio/devices/iio:device*/
hexdump -C -n 32 /sys/bus/i2c/devices/1-0050/eeprom
ls /sys/bus/usb/devices
ls /sys/class/udc
ip link
for n in /sys/class/net/eth*; do echo "$n"; readlink -f "$n/device"; done
```

- USDHC1 对应 mmcblk0（eMMC），USDHC2 对应 mmcblk1（TF 卡，GPIO3_IO00 检测）。先按容量确认，内存系统不依赖任何根分区。
- ETH1 是 EQOS（428a0000，PHY 1，GPIO3_IO28 复位），ETH2 是 FEC（42890000，PHY 2，GPIO3_IO30 复位）。各使用独立 MDIO 和 YT8531C。设备树别名依次为 ethernet1、ethernet0。按上面实际设备路径确认接口名。接入有 DHCP 的网络，执行 `udhcpc -i eth0 -s /etc/udhcpc.script -n -q`、`ip route`，再 ping 网关。换接口重复。
- USB1 Type-C 由 U35 控制 ID 和外部 VBUS 电路，USB2 接 CH334R 集线器。用两个 U 盘核查枚举。USB1 设备模式需另行通过 configfs 绑定 gadget，默认不开启 USB 服务。
- 红灯 GPIO2_IO21 高有效。用户按键 GPIO1_IO10 低有效，对应 KEY_PROG1。按 /proc/bus/input/devices 中的 Handlers 选择 event 节点，例如 `hexdump -C /dev/input/event0`，按键后检查事件。ONOFF 和 RTC 由 BBNSM 提供。
- AT24C64 在 I²C2 地址 0x50。ADC1 参考电压按 1.8 V 配置，按 JP2 跳线选择测试通道。显示屏、触摸、ES8390 音频和扩展模块未配置。

## 重建

在内核源码根目录执行。需要完整 LLVM 21 工具链（含 ld.lld）、make、flex、bison、bc 和内核构建依赖。使用 GCC 时去掉 LLVM，改用 `export CROSS_COMPILE=aarch64-linux-gnu-`。内核和 DTB 可独立编译。

```sh
export ARCH=arm64 LLVM=-21
make O=out-atk atk_dlimx91s_defconfig
make O=out-atk -j6 Image modules freescale/imx91-atk-dlimx91s.dtb
```

生成启动包还需 file、gzip、sfdisk、e2fsprogs、cpio、fdtget、Python 3、静态链接的 ARM64 BusyBox 及本板的 flash.bin。这里使用 Ubuntu resolute 的 busybox-static:arm64 1:1.37.0-7ubuntu1，需包含 sh、setsid、cttyhack、ip、udhcpc 和 --install 支持。以已下载的 ARM64 软件包为例：

```sh
dpkg-deb -x busybox-static_*_arm64.deb out-atk/busybox-root
flash=../u-boot-2026.10/out-atk/flash.bin
tools/atk-dlimx91s/mkboot.sh out-atk out-atk/busybox-root/usr/bin/busybox "$flash"
python3 tools/atk-dlimx91s/verify.py out-atk "$flash"
```

验证脚本检查驱动、DTB、MBR、引导容器偏移和分区文件内容。PL011 仅用于 QEMU virt 串口自测。模拟器使用自行生成的设备树，只能验证内核和用户空间启动，板级外设需真板验证。

如需持久化系统，另备包含 ARM64 用户空间、/sbin/init 和 ttyLP0 登录服务的 ext4 根分区。复制启动配置到该卡，删除 initrd 行，将 append 改为 `console=ttyLP0,115200 earlycon root=PARTUUID=<实际根分区标识> rootfstype=ext4 rootwait rw`。可用 `make O=out-atk modules_install INSTALL_MOD_PATH=<根文件系统目录>` 安装可选模块。
