# ATK-DLIMX91S USB Wi-Fi 和蓝牙

将两只适配器插到开发板 Type-A Host 接口。现有设备树已通过 USB2 启用板载集线器。

| 适配器 | USB ID | 驱动 |
| --- | --- | --- |
| 水星 UX3 免驱版（AIC8800DC） | `a69c:5721` 切换至 `2357:0147` | `aic_load_fw.ko`、`aic8800_fdrv.ko` |
| Actions ATS2851 蓝牙 | `10d7:b012` | 内建 `btusb`，含 ATS2851 兼容处理 |

## 构建与安装

构建脚本从 Alpha 驱动仓库的 `c8f8ba7` 读取驱动、工具源码和板端脚本，
并使用 Alpha 已验证的 `aic8800DC` 固件。i.MX91 补丁让 USB 异步探测在
用户空间的根文件系统中打开固件，因此从 NFS 启动时也可热插拔网卡。
依赖见主 README 的内核构建章节，
另外需要 Git、pkg-config 和具备 ARM64 libc 开发文件的 GCC 交叉工具链。

~~~sh
tools/atk-dlimx91s/build-usb-wireless.sh
# 内核也可使用带 LLD 的 LLVM 21，用户空间工具仍由 ARM64 GCC 构建。
# LLVM=-21 tools/atk-dlimx91s/build-usb-wireless.sh
~~~

脚本默认读取 `/home/woody/alpha/woody/driver/wifi`。
可用 `ALPHA_WIFI` 指定该目录，用 `AIC_FIRMWARE` 指向完整的 `aic8800DC`
固件目录。安装了 Ubuntu 的 `wireless-regdb` 时，脚本也会打包主机的法规数据库及签名。

以下命令将 ARM64 模块、固件和工具安装到现有 NFS 根，
并将测试内核发布到 TFTP 的 `imx91/usb-wireless/` 路径。

~~~sh
cd out-atk/usb-wireless/deploy
sha256sum -c SHA256SUMS
tar --no-same-owner --no-overwrite-dir -xzf rootfs-overlay.tar.gz -C /home/woody/imx91/rootfs
sudo install -d /srv/tftp/imx91/usb-wireless
sudo install -m 0644 Image imx91-atk-dlimx91s.dtb /srv/tftp/imx91/usb-wireless/
~~~

## 启动和检查

沿用主 README 的 ETH1 直连设置及 NFS 启动参数，在 U-Boot 中改用以下两个路径。
确认两次下载完成后再执行 `booti 0x80400000 - 0x88000000`。

~~~text
tftpboot 0x80400000 imx91/usb-wireless/Image
tftpboot 0x88000000 imx91/usb-wireless/imx91-atk-dlimx91s.dtb
~~~

进入 Linux 后以 root 执行以下命令。预期 `uname -r` 为
`7.3.9-atk-usb-wireless`，Wi-Fi 脚本输出无线接口名，蓝牙目录下出现 `hci0`。

~~~sh
uname -r
wifi-load.sh
ls /sys/class/bluetooth
dmesg | grep -Ei 'a69c|5721|2357|0147|aic8800|10d7|b012|bluetooth|btusb'
~~~

`wifi-load.sh` 负责弹出虚拟光盘、加载两个模块并等待无线接口。
若未出现接口，执行 `wifi-diag.sh` 核对切换后的 USB ID 及固件加载日志。

使用 2.4 GHz WPA2-PSK 热点测试，保留 ETH1 有线连接，并选择与有线 NFS 不同的子网。
以下示例把凭据存放在板端 `/run` 中，也适用于以只读方式挂载的 NFS 根。
请将法规域改为实际所在地，并将 `wlan0` 替换为加载脚本报告的接口。

~~~sh
umask 077
printf 'SSID: '; read -r ssid
printf 'Wi-Fi password: '; stty -echo; read -r password; stty echo; printf '\n'
{
    printf 'ctrl_interface=/run/wpa_supplicant\ncountry=CN\n'
    printf '%s\n' "$password" | wpa_passphrase "$ssid" | sed '/^[[:space:]]*#psk=/d'
} > /run/imx91-wpa.conf
unset ssid password
wifi-connect.sh wlan0 /run/imx91-wpa.conf
wpa_cli -i wlan0 status
ip -4 addr show dev wlan0
~~~

预期 `wpa_state=COMPLETED` 并获得 DHCP 地址。用
`ping -I wlan0 -c 3 <无线网关地址>` 验证无线链路。

如根文件系统已安装 ARM64 BlueZ 的 `btmgmt`，可检查控制器并扫描 BLE。
将一个测试设备置于广播状态，看到扫描结果后按 Ctrl-C 退出。

~~~sh
btmgmt info
btmgmt power off
btmgmt le on
btmgmt power on
btmgmt find -l
~~~

已在 ATK-DLIMX91S 上验证 ETH1 NFS 启动、UX3 模式切换、USB 重新枚举后
固件加载与 `wlan0` 扫描，以及 ATS2851 的 `hci0` 上电和 BLE 广播扫描。
WPA2 关联、DHCP 和蓝牙配对待按现场网络和设备验证。
