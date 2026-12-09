# Validation record

The build ran on x86-64 Ubuntu 24.04 in WSL2. Its input archive is pinned by SHA-256, with the Cudy toolchain, four OpenWrt feed revisions and two AmneziaWG source revisions fixed in the build scripts. The first run exposed OpenSSL 3 deprecation warnings treated as errors by Cudy's host `oem-sign` Makefile, and Windows entries that broke GNU `find -execdir` under WSL. The build scopes the compiler flag to deprecated declarations in that host utility and uses a Linux-only build `PATH`.

| Check | Result |
| --- | --- |
| OpenWrt `make world` | Completed for `hisilicon/luofu` profile R141 with LuCI and userspace AmneziaWG. |
| Kernel | Linux 5.10.201 ARM uImage, 3,172,056 bytes. Header and payload CRCs match. `CONFIG_TUN=y` in the built kernel. |
| Device tree | `fdtoverlay` applies the R141 overlay. The verifier checks the eight partitions, all nine active-low LED GPIOs and both button codes. The base DTB matches stock. |
| Root filesystem | XZ SquashFS with LuCI, uHTTPd, dnsmasq, netifd protocol script, `awg` and `amneziawg-go`. The script checks required files and ARM ELF headers. |
| VPN packet path | The binaries extracted from the built SquashFS completed two IPv4 ICMP exchanges in each direction across two isolated Linux network namespaces, with separate TUN devices, a veth UDP underlay and QEMU Cortex-A9 user-mode emulation. |
| Previous experiment | SHA-256 checks passed for the supplied archive members. Its recorded OEM source SquashFS hash matches the independently extracted 2.4.9 stock root filesystem. The retained Go packet test also passed against the pinned source in QEMU using an in-memory transport. |
| Stock update verification | Cudy's original ARM `oem-check` accepted official 2.4.6 and 2.4.9 using board `R141` and bootloader size `0x100000`. Flipping one byte in a local copy of each SquashFS payload caused the verifier to reject both with an RSA hash failure. |
| Hardware and installer | Boot, reset/WPS, LEDs, Ethernet, Wi-Fi, WAN failover, netifd/LuCI runtime and LAN forwarding await a signed transition image and tests on retail R141 hardware. |

## Stock reference hashes

These are SHA-256 values of the `.bin` members of the official ZIP files. [Cudy WR1300 5.0 downloads](https://www.cudy.com/pages/download-center/wr1300-5-0)

| Release | SHA-256 |
| --- | --- |
| 2.4.6 | `566cd702bfac868ec651a7346aa48cb5e2da1bcf28d7e670df8efa5c79d5c3e2` |
| 2.4.9 | `fc049b8465adb0e77ea0b41652daf73cb93feeac77c0d0c6771fd1d52471d180` |
| Shared stock base DTB | `61505f69b2f4bd400a6e613834533b8d18a63569e78c66a6eae8f26ab2d3f3fd` |
| Shared stock board DTBO | `f11c3770a24c11cf69afec0c7a62b164f666fdf7200dc4090a82ac341f87c363` |
