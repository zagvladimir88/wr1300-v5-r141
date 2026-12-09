#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Validate R141 development components without assembling an update image."""

import argparse
import hashlib
import struct
import subprocess
import tempfile
import zlib
from pathlib import Path


PARTITIONS = {
    "esbc": (0x000000, 0x040000),
    "uboota": (0x040000, 0x100000),
    "enva": (0x140000, 0x010000),
    "fac": (0x150000, 0x050000),
    "bdinfo": (0x1A0000, 0x010000),
    "kernela": (0x1B0000, 0x500000),
    "rootfsa": (0x6B0000, 0x1400000),
    "rootfs_data": (0x1AB0000, 0x550000),
}
LEDS = {
    "power_led": 24, "internet_led": 16, "lan1_led": 2, "lan2_led": 3,
    "lan3_led": 4, "lan4_led": 5, "wan": 7, "wifi2": 0, "wifi5": 1,
}
KEYS = {"reset": (25, 408), "wps": (28, 529)}
ROOTFS_FILES = (
    "etc/openwrt_release",
    "lib/netifd/proto/amneziawg.sh",
    "usr/bin/amneziawg-go",
    "usr/bin/awg",
    "usr/sbin/dnsmasq",
    "usr/sbin/uhttpd",
    "www/cgi-bin/luci",
    "www/luci-static/resources/protocol/amneziawg.js",
)


def command(*args):
    return subprocess.check_output(args)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_dts(base, overlay, merged):
    command("fdtoverlay", "-i", base, "-o", merged, overlay)
    model = command("fdtget", "-t", "s", merged, "/", "model").decode().strip()
    require(model == "hsan luofu/R141", f"Unexpected device model: {model}")
    controller = command("fdtget", "-t", "s", merged, "/__symbols__", "fmc").decode().strip()
    table = f"{controller}/partitions"
    nodes = command("fdtget", "-l", merged, table).decode().splitlines()
    actual = {}
    for node in nodes:
        path = f"{table}/{node}"
        label = command("fdtget", "-t", "s", merged, path, "label").decode().strip()
        require(label not in actual, f"Duplicate partition label: {label}")
        cells = command("fdtget", "-t", "x", merged, path, "reg").decode().split()
        actual[label] = tuple(int(value, 16) for value in cells)
    require(actual == PARTITIONS, f"Unexpected partition table: {actual}")
    end = 0
    for label, (offset, size) in sorted(actual.items(), key=lambda item: item[1]):
        require(offset == end, f"Gap or overlap at {label}")
        end = offset + size
    require(end == 32 << 20, "Expected a 32 MiB flash map")
    porta = command("fdtget", "-t", "s", merged, "/__symbols__", "porta").decode().strip()
    gpio_controller = command("fdtget", "-t", "u", merged, porta, "phandle").decode().strip()
    for node, pin in LEDS.items():
        gpio = command("fdtget", "-t", "u", merged, f"/gpio-leds/{node}", "gpios").decode().split()
        require(gpio == [gpio_controller, str(pin), "1"], f"Unexpected GPIO for {node}")
    for node, (pin, code) in KEYS.items():
        path = f"/gpio-keys-polled/{node}"
        gpio = command("fdtget", "-t", "u", merged, path, "gpios").decode().split()
        keycode = command("fdtget", "-t", "u", merged, path, "linux,code").decode().strip()
        require(gpio == [gpio_controller, str(pin), "1"] and keycode == str(code), f"Unexpected key {node}")
    print(f"DTB + DTBO: {model}, {len(actual)} partitions, {end >> 20} MiB, GPIOs match stock")


def verify_kernel(kernel):
    data = kernel.read_bytes()
    require(64 <= len(data) <= PARTITIONS["kernela"][1], "Kernel falls outside partition size")
    header = bytearray(data[:64])
    magic, hcrc, _, size, load, entry, dcrc, os_id, arch, image_type, _ = struct.unpack_from(
        ">7I4B", header
    )
    require(magic == 0x27051956 and (os_id, arch, image_type) == (5, 2, 2), "Expected ARM Linux uImage")
    header[4:8] = bytes(4)
    require(zlib.crc32(header) == hcrc, "uImage header CRC mismatch")
    require(size == len(data) - 64 and zlib.crc32(data[64:]) == dcrc, "uImage payload size or CRC mismatch")
    require((load, entry) == (0x80608000, 0x80608000), "Unexpected R141 uImage load or entry address")
    print(f"uImage: {len(data)} bytes, load=0x{load:08x}, entry=0x{entry:08x}, CRCs valid")


def verify_rootfs(rootfs):
    require(rootfs.stat().st_size <= PARTITIONS["rootfsa"][1], "Rootfs exceeds partition size")
    with rootfs.open("rb") as stream:
        header = stream.read(96)
    require(len(header) == 96 and header[:4] == b"hsqs", "Expected a SquashFS superblock")
    major, minor = struct.unpack_from("<HH", header, 28)
    used = struct.unpack_from("<Q", header, 40)[0]
    require((major, minor) == (4, 0) and 96 <= used <= rootfs.stat().st_size, "Invalid SquashFS size or version")

    for path in ROOTFS_FILES:
        content = command("unsquashfs", "-cat", rootfs, path)
        require(content, f"Empty or absent rootfs file: {path}")
        if path == "etc/openwrt_release":
            require(b"DISTRIB_TARGET='hisilicon/luofu'" in content, "Unexpected OpenWrt target")
            require(b"DISTRIB_ARCH='arm_cortex-a9'" in content, "Unexpected OpenWrt architecture")
        elif path in ("usr/bin/amneziawg-go", "usr/bin/awg", "usr/sbin/dnsmasq", "usr/sbin/uhttpd"):
            require(content[:6] == b"\x7fELF\x01\x01" and content[18:20] == b"\x28\x00", f"Expected ARM ELF: {path}")
    print(f"SquashFS: {used} bytes, required ARM binaries, netifd and LuCI files present")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dtb", type=Path, required=True)
    parser.add_argument("--dtbo", type=Path, required=True)
    parser.add_argument("--kernel", type=Path)
    parser.add_argument("--rootfs", type=Path)
    args = parser.parse_args()
    try:
        with tempfile.TemporaryDirectory() as temp:
            verify_dts(args.dtb, args.dtbo, Path(temp) / "r141.dtb")
        if args.kernel:
            verify_kernel(args.kernel)
        if args.rootfs:
            verify_rootfs(args.rootfs)
        for path in (args.dtb, args.dtbo, args.kernel, args.rootfs):
            if path:
                print(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Verification failed: {error}\n")


if __name__ == "__main__":
    main()
