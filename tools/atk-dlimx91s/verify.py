#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Check the generated TF image and boot files without mounting the image."""
import gzip
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def check(ok, message):
    if not ok:
        raise SystemExit(message)


def verify(out, flash):
    boot = out / 'boot'
    dtb = boot / 'imx91-atk-dlimx91s.dtb'

    def get(path, prop, fmt='s'):
        return subprocess.check_output(
            ['fdtget', '-t', fmt, dtb, path, prop], text=True).strip()

    config = (out / '.config').read_text().splitlines()
    for opt in ('ARCH_MXC PINCTRL_IMX91 CLK_IMX93 GPIO_VF610 SERIAL_FSL_LPUART_CONSOLE '
                'MMC_BLOCK MMC_SDHCI_ESDHC_IMX EXT4_FS BLK_DEV_INITRD RD_GZIP '
                'FEC DWMAC_IMX8 MOTORCOMM_PHY USB_CHIPIDEA_IMX USB_CHIPIDEA_HOST '
                'USB_CHIPIDEA_UDC USB_STORAGE I2C_IMX_LPI2C EEPROM_AT24 IMX93_ADC '
                'KEYBOARD_GPIO LEDS_GPIO IMX91_THERMAL RTC_DRV_BBNSM').split():
        check(f'CONFIG_{opt}=y' in config, f'Missing built-in driver: {opt}')
    check(get('/', 'compatible') == 'alientek,atk-dlimx91s fsl,imx91', 'Wrong DTB')
    check(get('/chosen', 'stdout-path') == 'serial0:115200n8', 'Wrong console')
    check(get('/memory@80000000', 'reg', 'x') == '0 80000000 0 40000000', 'RAM')
    for alias, addr in dict(serial0='44380000', mmc0='42850000', mmc1='42860000',
                            ethernet0='42890000', ethernet1='428a0000',
                            usb0='4c100000', usb1='4c200000', i2c1='44350000').items():
        path = get('/aliases', alias)
        check(path.endswith('@' + addr) and get(path, 'status') == 'okay', alias)
    for alias, phy, pin in [('ethernet0', 2, 30), ('ethernet1', 1, 28)]:
        mac = get('/aliases', alias)
        node = f'{mac}/mdio/ethernet-phy@{phy}'
        check(get(node, 'phandle', 'u') == get(mac, 'phy-handle', 'u'), alias)
        gpio = get('/aliases', 'gpio2')
        check(get(node, 'reset-gpios', 'u') == f"{get(gpio, 'phandle', 'u')} {pin} 1",
              f'{alias} reset')
    check(get(get('/aliases', 'usb0'), 'dr_mode') == 'otg', 'USB1')
    check(get(get('/aliases', 'usb1'), 'dr_mode') == 'host', 'USB2')
    print('Built-in drivers, RAM, console, MMC, PHY resets and USB roles OK')

    image = gzip.decompress((out / 'atk-dlimx91s.img.gz').read_bytes())
    loader = flash.read_bytes()
    check(loader and image[32768:32768+len(loader)] == loader, 'flash.bin mismatch')
    check(image[510:512] == b'\x55\xaa', 'Invalid MBR')
    start, size = struct.unpack_from('<II', image, 446 + 8)
    check(start == 8192 and (start + size) * 512 == len(image), 'Partition bounds')
    with tempfile.TemporaryDirectory() as tmp:
        part = Path(tmp) / 'boot.ext4'
        part.write_bytes(image[start*512:])
        subprocess.run(['e2fsck', '-fn', part], check=True)
        for name in ['Image', dtb.name, 'initramfs.cpio.gz', 'extlinux/extlinux.conf']:
            data = subprocess.check_output(['debugfs', '-R', 'cat /' + name, part])
            check(data and data == (boot / name).read_bytes(), f'{name} mismatch')
    kernel = (boot / 'Image').read_bytes()
    check(kernel[56:60] == b'ARM\x64', 'Missing arm64 Image magic')
    check(0x80400000 + len(kernel) < 0x87000000, 'Kernel overlaps script address')
    archive = gzip.decompress((boot / 'initramfs.cpio.gz').read_bytes())
    names = subprocess.check_output(['cpio', '-it'], input=archive).decode().splitlines()
    for name in ('dev/console', 'bin/busybox', 'bin/sh', 'init', 'etc/udhcpc.script'):
        check(name in names, 'Missing ' + name)
    print('MBR, flash.bin, ext4 files, ARM64 Image and initramfs OK')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        raise SystemExit('Usage: verify.py kernel-output flash.bin')
    verify(Path(sys.argv[1]), Path(sys.argv[2]))
