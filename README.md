# ALIENTEK ATK-DLIMX91S · Linux 7.3.9

本仓库包含正点原子 ATK-DLIMX91S V1.1（i.MX91、1 GiB LPDDR4、8 GB eMMC）的 Linux 内核、[板级设备树](arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dts)和[内核配置](arch/arm64/configs/atk_dlimx91s_defconfig)。

下文采用真板验证过的有线直连方式。U-Boot 2026.10 通过 TFTP 下载 ARM64 内核和设备树，Linux 通过 NFSv3 挂载 Ubuntu 主机上的根文件系统。更新内核时只需替换主机上的文件，无需重写 TF 卡或 eMMC。

| 项目 | 本文示例 |
| --- | --- |
| Ubuntu 主机 | 有线网卡 `eno1`，`192.168.6.226/24` |
| 开发板 | 网口 **ETH1**（EQOS，`eth1`），`192.168.6.200/24` |
| 调试串口 | `ttyLP0`，115200 8N1，无流控 |
| TFTP 根目录 | `/srv/tftp` |
| NFS 根目录 | `/home/woody/imx91/rootfs` |

**前提**：开发板已能进入 U-Boot 命令行，主机已有可启动的 ARM64 根文件系统，包含可执行的 `/sbin/init`、所需运行库及 `/dev`、`/proc`、`/sys` 等挂载点。U-Boot 和根文件系统需另行准备。以下主机命令均从仓库根目录执行。

## 1. 交叉编译内核和设备树

在 Ubuntu 安装构建工具和网络服务，使用 GCC 交叉编译：

```bash
sudo apt update
sudo apt install build-essential gcc-aarch64-linux-gnu flex bison bc \
    libssl-dev libelf-dev kmod tftpd-hpa tftp-hpa nfs-kernel-server nfs-common

export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
make O=out-atk atk_dlimx91s_defconfig
make O=out-atk -j"$(nproc)" Image modules freescale/imx91-atk-dlimx91s.dtb
```

也可使用完整的 LLVM 21 工具链（含 LLD）。此时将上面的 `export CROSS_COMPILE=...` 换成 `export LLVM=-21`，保留 `ARCH=arm64`。首次构建或重置配置时执行 defconfig，日常增量编译只需执行最后一条 make 命令。

| 文件 | 编译输出路径 | U-Boot 加载地址 |
| --- | --- | --- |
| ARM64 内核 | `out-atk/arch/arm64/boot/Image` | `0x80400000` |
| 设备树 | `out-atk/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dtb` | `0x88000000` |

板级配置已将网卡、PHY 和 NFS 根挂载所需的驱动编入内核。若要使用额外模块，可执行：

```bash
make O=out-atk modules_install INSTALL_MOD_PATH=/home/woody/imx91/rootfs
```

## 2. 配置主机网络和 TFTP

网线连接主机 `eno1` 和开发板 **ETH1**。先用 `ip -4 addr show dev eno1` 检查地址。若这块专用网卡还未配置地址，可临时执行：

```bash
sudo ip link set eno1 up
sudo ip addr add 192.168.6.226/24 dev eno1
```

确认 `/etc/default/tftpd-hpa` 中设置了 `TFTP_DIRECTORY="/srv/tftp"`。部署文件并启动服务：

```bash
sudo install -d -m 0755 /srv/tftp/imx91
sudo install -m 0644 out-atk/arch/arm64/boot/Image /srv/tftp/imx91/
sudo install -m 0644 out-atk/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dtb /srv/tftp/imx91/
sudo systemctl restart tftpd-hpa
```

可在主机上通过 TFTP 回读文件。两次 `cmp` 均无输出表示内容一致。

```bash
tmp=$(mktemp -d)
tftp -m binary 192.168.6.226 -c get imx91/Image "$tmp/Image"
cmp "$tmp/Image" out-atk/arch/arm64/boot/Image
tftp -m binary 192.168.6.226 -c get imx91/imx91-atk-dlimx91s.dtb "$tmp/board.dtb"
cmp "$tmp/board.dtb" out-atk/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s.dtb
```

## 3. 导出 NFS 根文件系统

在主机的 `/etc/exports` 中为开发板设置一条规则。如果该目录已在此文件或 `/etc/exports.d/` 中导出，请修改已有规则，避免重复导出。

```text
/home/woody/imx91/rootfs 192.168.6.200(rw,sync,no_root_squash,no_subtree_check)
```

此示例允许板上的 root 以主机 root 权限读写共享目录，仅适用于可信直连开发环境。若只需在主机修改文件，可用 `ro,sync,root_squash,no_subtree_check`，并将下一步启动参数中的 `rw` 改为 `ro`。

```bash
sudo systemctl start nfs-kernel-server
sudo exportfs -rav
sudo exportfs -v
showmount -e localhost
```

确认导出列表中有 `/home/woody/imx91/rootfs`，允许的客户端为 `192.168.6.200`。开发板运行期间主机和网络需要保持在线。

## 4. 在 U-Boot 下载并启动 Linux

上电后按键打断自动启动，在 **U-Boot 串口**中执行：

```text
setenv ethact eth1
setenv ethrotate no
setenv ipaddr 192.168.6.200
setenv serverip 192.168.6.226
setenv netmask 255.255.255.0
ping 192.168.6.226
```

看到 `host 192.168.6.226 is alive` 后，下载内核和设备树。文件名相对于 TFTP 根目录。

```text
tftpboot 0x80400000 imx91/Image
tftpboot 0x88000000 imx91/imx91-atk-dlimx91s.dtb
```

确认两次都出现 `Bytes transferred` 后，再执行下面两条命令。整行 `setenv bootargs` 一次输入。直连无需网关，`ip=` 中连续的两个冒号要保留。

```text
setenv bootargs console=ttyLP0,115200 earlycon root=/dev/nfs rw nfsroot=192.168.6.226:/home/woody/imx91/rootfs,vers=3,tcp,nolock ip=192.168.6.200:192.168.6.226::255.255.255.0:atk-dlimx91s:eth1:off init=/sbin/init
booti 0x80400000 - 0x88000000
```

`booti` 启动 ARM64 的 `Image`。中间的 `-` 表示不加载 initramfs，内核将直接挂载 NFS 根目录。

## 5. 验证启动

串口出现 `VFS: Mounted root (nfs filesystem)` 和 `Run /sbin/init as init process` 后，在开发板的 Linux Shell 中执行：

```sh
uname -r
ip -4 addr show eth1
awk '$2 == "/" {print $1, $3, $4}' /proc/mounts
ping -c 4 192.168.6.226
```

预期内核版本以 `7.3.9-atk` 开头，网口地址为 `192.168.6.200/24`，根挂载来源为 `192.168.6.226:/home/woody/imx91/rootfs`，类型为 `nfs`。读写模式下可在板上执行 `echo imx91 > /home/nfs-test.txt`，再在主机查看 `/home/woody/imx91/rootfs/home/nfs-test.txt`。

## 6. 验证板载音频

使用同一次构建生成的 `Image` 和 DTB 启动。板载 ES8390 通过 I²C1（7 位地址 `0x13`）配置，通过 SAI1 传输 I²S 音频。板级配置使用 12.288 MHz MCLK，硬件 PCM 采样率为 48 kHz。

在开发板上用 `alsa-utils` 查看 `ATK-ES8390` 声卡，插入耳机并测试左右声道。将命令中的 `0` 替换为 `aplay -l` 显示的声卡编号。

```sh
aplay -l
arecord -l
amixer -c 0 sset DACL 40%
amixer -c 0 sset DACR 40%
speaker-test -D hw:0,0 -c 2 -r 48000 -F S16_LE -t sine -l 1
```

对着板载麦克风说话，录音 5 秒后用耳机回放。板载麦克风接在第一路模拟输入。

```sh
arecord -D hw:0,0 -c 2 -r 48000 -f S16_LE -d 5 /tmp/atk-mic.wav
aplay -D hw:0,0 /tmp/atk-mic.wav
```

## 7. 启用 Alpha 的 LCD 和触控

将 Alpha 的 ATK-MD0700R（1024×600、GT911）通过 ATK-DLIMX91S-LCD V0.1 转接板接到 i.MX91。使用 LCD 专用 DTB 启用 LCDIF、GPIO 背光及 LPI2C6 触控。转接板接出 RGB 各通道的高 5/6/5 位，LCDIF 按 RGB888 数据位置输出，并在扫描输出时补偿红蓝接线。LCD 版 DRM 扫描缓冲使用 XRGB8888，背光支持开关。面板标称像素时钟为 51.2 MHz，配置的 Video PLL 经 11 分频后约为 50.91 MHz。

GT911 使用驱动内置的 I²C 轮询模式。转接板上的触控中断曾触发 `nobody cared`，随后被内核禁用。INT 引脚仍用于 GT911 复位后的地址选择。

设置第 1 节的交叉编译环境后，构建内核和 LCD 版 DTB，再按第 2 节部署同一轮构建的 `Image` 和 LCD DTB。

```bash
make O=out-atk atk_dlimx91s_defconfig
make O=out-atk -j"$(nproc)" Image freescale/imx91-atk-dlimx91s-lcd.dtb
sudo install -m 0644 out-atk/arch/arm64/boot/Image /srv/tftp/imx91/
sudo install -m 0644 out-atk/arch/arm64/boot/dts/freescale/imx91-atk-dlimx91s-lcd.dtb /srv/tftp/imx91/
```

在第 4 节的 U-Boot 命令中，将设备树下载命令换成 `tftpboot 0x88000000 imx91/imx91-atk-dlimx91s-lcd.dtb`。

进入 Linux 后检查 DRM、帧缓冲和 GT911。用 `modetest -M imx-lcdif -c` 找到 DPI 连接器编号，再用 `modetest -M imx-lcdif -s <连接器编号>:1024x600@XR24` 确认图案与颜色。用 `evtest` 选择 Goodix 输入设备，检查四角及滑动。

```sh
ls /dev/dri/card* /dev/fb0 /sys/class/backlight/
cat /sys/class/drm/card*-DPI-*/modes
grep -A6 'Goodix' /proc/bus/input/devices
```

## 常见问题

| 现象 | 检查方法 |
| --- | --- |
| U-Boot 提示 `serverip' not set` | 执行 `setenv serverip 192.168.6.226`。手动设置的环境变量在本板当前 U-Boot 重启后会丢失。 |
| TFTP 超时或找不到文件 | 检查 ETH1 接线、主机 IP、TFTP 根目录、文件名大小写和防火墙。先完成第 2 步回读测试。 |
| Linux 停在 IP-Config 等待链路 | 检查 `ip=` 中的 Linux 网口名。若换接 ETH2，按实际接口名调整 `ethact` 和 `ip=`。 |
| NFS 挂载被拒绝 | 对照 `sudo exportfs -v` 核对共享路径、板子 IP 和读写权限。超时时检查 rpcbind、mountd 和 NFSv3 的防火墙规则。 |

如需上电自动下载，参阅 [TFTP 自动启动说明](tools/atk-dlimx91s/TFTP.md)和 [U-Boot 脚本](tools/atk-dlimx91s/tftp.cmd)。脚本默认只读挂载。另有 [TF 卡内存系统启动说明](tools/atk-dlimx91s/README.md)和 [DHCP 网络下的 NFS 启动说明](tools/atk-dlimx91s/NFS.md)。

水星 UX3 免驱版 Wi-Fi 和 Actions ATS2851 蓝牙适配器的构建、部署及板端验证见 [USB 无线适配器](tools/atk-dlimx91s/USB-WIRELESS.md)。
