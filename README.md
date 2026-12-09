# OpenWrt development build for Cudy WR1300 V5.0 (R141)

This repository builds and checks development components for the Cudy WR1300 UN5.0, board R141. It uses Cudy's OpenWrt 22.03.6 source tree for HiSilicon Luofu (`hisilicon/luofu`, `ac1200_spi_nor`), builds Linux 5.10.201 and adds LuCI and userspace AmneziaWG. OpenWrt 22.03 is a legacy development baseline for this hardware.

**Status.** The ARM kernel, SquashFS root filesystem, DTB and DT overlay build successfully. The build verifies the partition map and GPIO assignments against stock evidence. In a three-machine QEMU lab, a separate LAN client reached a remote host through the built OpenWrt userspace, firewall and AmneziaWG tunnel. Retail boot, physical Ethernet, Wi-Fi and whole-home traffic still require hardware validation. These development components are unsuitable for the stock upgrade and recovery interfaces.

## Review requested from Cudy

Please review the [R141 board patch](patches/0001-r141-match-stock-partitions-and-gpios.patch) and the [board findings](docs/board.md). Both stock releases include a `bdinfo` sector that shifts the firmware partitions by 64 KiB relative to the GPL DTS. The stock overlays also supply the reset/WPS and front-panel LED assignments.

1. Confirm the partition and GPIO mapping for retail WR1300 UN5.0 units, including the factory data and calibration locations.
2. Provide the signed R141 intermediate firmware and its supported handoff and recovery procedure. Please specify the accepted image container, header, DTB/DTBO placement and any kernel ABI requirements.
3. Identify the supported build inputs and redistribution terms for the Luofu switch, Ethernet PHY and Wi-Fi stack, including the required driver sources or redistributable packages and per-device calibration procedure.

## Build on Linux or WSL2

Use x86-64 Ubuntu 24.04 with a regular user account. Keep the build directory on a native Linux filesystem. The build downloads source packages and Go modules. Obtain `GPL-for-TR-AC1200.tar.gz` from Cudy support. The build accepts the following archive SHA-256.

```text
9562bc7199d709ef3b1ff1c4f071e18fa0eb44d404cb28fd6f6fcd75852b0da1
```

```sh
sudo apt-get update
sudo apt-get install -y build-essential clang flex bison gawk gcc-multilib \
  g++-multilib gettext git libncurses-dev libssl-dev python3-setuptools rsync \
  unzip zlib1g-dev file wget ca-certificates device-tree-compiler qemu-user \
  squashfs-tools u-boot-tools golang-go zstd curl cpio time gperf swig \
  iproute2 iputils-ping pkg-config

JOBS=8 bash scripts/build.sh build /path/to/GPL-for-TR-AC1200.tar.gz "$HOME/r141-build"
```

The build pins the four OpenWrt feeds to the revisions from Cudy's archive. It verifies the AmneziaWG source archives by SHA-256 and uses Go 1.25.11 for `linux/arm` with `GOARM=7,softfloat`. The `prepare` action stops after configuring the tree. The `awg` action builds and checks the two AmneziaWG binaries. Set `DL_CACHE` to reuse an OpenWrt source-download directory across builds.

The `artifacts` directory under the build directory contains `r141-kernel.uImage`, `r141-rootfs.squashfs`, `luofu.dtb`, `ac1200_spi_nor_wrt.dtbo` and `SHA256SUMS`. The build stops if the expected R141 profile, built-in TUN, image integrity, flash map, GPIO mapping or required LuCI and VPN files fail validation.

```sh
artifacts="$HOME/r141-build/artifacts"
(cd "$artifacts" && sha256sum -c SHA256SUMS)
python3 scripts/verify.py \
  --dtb "$artifacts/luofu.dtb" --dtbo "$artifacts/ac1200_spi_nor_wrt.dtbo" \
  --kernel "$artifacts/r141-kernel.uImage" --rootfs "$artifacts/r141-rootfs.squashfs"

sudo bash scripts/test-tunnel.sh "$artifacts/r141-rootfs.squashfs"
```

The tunnel test runs the locally built ARM binaries in two temporary Linux network namespaces. See [validation notes](docs/validation.md) for what each test covers and [AmneziaWG configuration](docs/amneziawg.md) for the network interface and firewall setup to validate on hardware.

An additional router integration test runs the built userspace on QEMU's generic ARM `virt` board. It uses a pinned Debian guest kernel and temporary Unix sockets for the virtual Ethernet links. The script checks the Debian package checksum before unpacking it. Run from a native Linux working directory.

```sh
sudo apt-get install -y qemu-system-arm fakeroot kmod
deb=linux-image-6.1.0-50-armmp_6.1.176-1_armhf.deb
curl -fLO "https://deb.debian.org/debian/pool/main/l/linux/$deb"
fakeroot bash scripts/test-router.sh "$artifacts/r141-rootfs.squashfs" "$deb"
```

## Sources and scope

The repository contains build scripts, profile settings, the R141 DTS patch and integration code. The Cudy GPL archive, stock firmware, vendor binaries, previous experimental root filesystems, build outputs, signing keys and local connection profiles stay in local working directories.

- Cudy's stock R141 releases used for comparison. [WR1300 5.0 downloads](https://www.cudy.com/pages/download-center/wr1300-5-0)
- OpenWrt definitions for WR1300 V1–V4 and the V4 bring-up discussion. Those boards use the MediaTek `ramips/mt7621` target. [OpenWrt image definitions](https://github.com/openwrt/openwrt/blob/main/target/linux/ramips/image/mt7621.mk), [OpenWrt issue 22082](https://github.com/openwrt/openwrt/issues/22082)
- AmneziaWG userspace implementation and CLI at their pinned upstream revisions. [AmneziaWG-Go](https://github.com/amnezia-vpn/amneziawg-go/tree/08fe3d33bbb116be09a6183d02609311b8b0c9e8), [AmneziaWG tools](https://github.com/amnezia-vpn/amneziawg-tools/tree/ee0f0a9aa34ff0a0da4b3433b9512781cfe02843)

Project code is licensed under [GPL-2.0-only](LICENSE). Upstream sources retain their respective licenses and notices. No upstream or vendor firmware bundles are tracked here.
