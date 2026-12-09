#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
umask 022

repo=$(cd -- "$(dirname -- "$0")/.." && pwd)
if [[ $# != 3 || ! $1 =~ ^(prepare|build|awg)$ ]]; then
    echo "Usage: $0 {prepare|build|awg} GPL-for-TR-AC1200.tar.gz WORK_DIR" >&2
    exit 2
fi
action=$1
archive=$(realpath -- "$2")
work=$(realpath -m -- "$3")
jobs=${JOBS:-8}
if [[ $(uname -m) != x86_64 || $EUID == 0 || ! $jobs =~ ^[1-9][0-9]*$ ]]; then
    echo 'Use a non-root x86-64 Linux account and a positive JOBS value.' >&2
    exit 2
fi
if [[ $work == *[[:space:]]* || $work == /mnt/[a-z]/* || $work == "$repo" || $work == "$repo/"* ]]; then
    echo 'Use a separate Linux-native working directory without whitespace.' >&2
    exit 2
fi
mkdir -p -- "$work"
exec 9>"$work/.build.lock"
flock -n 9 || { echo 'A build already owns this work directory.' >&2; exit 1; }
export LC_ALL=C TZ=UTC
# WSL appends Windows PATH entries, some of which contain embedded colons or spaces.
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

vendor_digest=9562bc7199d709ef3b1ff1c4f071e18fa0eb44d404cb28fd6f6fcd75852b0da1
printf '%s  %s\n' "$vendor_digest" "$archive" | sha256sum --check --status
tree=$work/GPL-for-TR-AC1200/22.03
if [[ ! -f $work/.vendor-verified ]]; then
    if [[ -e $tree ]]; then
        echo 'Use a fresh work directory for the initial archive extraction.' >&2
        exit 1
    fi
    tar -xzf "$archive" -C "$work" --no-same-owner --no-same-permissions \
        --exclude='GPL-for-TR-AC1200/22.03/key-build*'
    printf '%s\n' "$vendor_digest" > "$work/.vendor-verified"
fi

cross=$tree/package/extra/hsan/src/tools/cross_toolchain/arm-mix510-linux/arm-mix510-linux/bin/arm-mix510-linux-
if [[ $action == awg ]]; then
    bash "$repo/scripts/build-awg.sh" "$work/awg" "$cross" "$jobs"
    exit
fi

# Ubuntu 24.04 uses OpenSSL 3. Preserve warnings and fail on other warning classes.
sed -i 's/^WFLAGS=-Wall -Werror$/WFLAGS=-Wall -Werror -Wno-error=deprecated-declarations/' \
    "$tree/tools/oem-sign/src/Makefile"

mkdir -p "$work/feeds"
cd "$tree"
for patch in "$repo"/patches/*.patch; do
    if ! git apply --reverse --check "$patch" 2>/dev/null; then
        git apply "$patch"
    fi
done
install -m 644 "$repo"/patches/netifd/*.patch package/network/config/netifd/patches-hisilicon/
dts_makefile=package/extra/hsan/feeds/hsan-dts/Makefile
if ! grep -q '^PKG_FILE_DEPENDS:=' "$dts_makefile"; then
    sed -i '/^PKG_SRC=/a PKG_FILE_DEPENDS:=$(DEVICE_DTS_DIR) $(PKG_SRC)' "$dts_makefile"
fi

while read -r name revision; do
    checkout=$work/feeds/$name
    if [[ ! -d $checkout/.git ]]; then
        git init -q "$checkout"
    fi
    if ! git -C "$checkout" cat-file -e "$revision^{commit}" 2>/dev/null; then
        git -C "$checkout" fetch --depth 1 "https://github.com/openwrt/$name.git" "$revision"
    fi
    git -C "$checkout" checkout --detach -q "$revision"
    printf 'src-link %s %s\n' "$name" "$checkout"
done < "$repo/config/feeds.lock" > feeds.conf
./scripts/feeds update -a
./scripts/feeds install -a

bash "$repo/scripts/build-awg.sh" "$work/awg" "$cross" "$jobs"
mkdir -p package/r141-amneziawg
cp -a "$repo/package/r141-amneziawg/." package/r141-amneziawg/
install -Dm755 "$work/awg/bin/awg" package/r141-amneziawg/bin/awg
install -Dm755 "$work/awg/bin/amneziawg-go" package/r141-amneziawg/bin/amneziawg-go

make R141_oemconfig
while IFS= read -r setting; do
    key=${setting#\# }
    key=${key%%[= ]*}
    sed -i -E "/^(# )?${key}(=| )/d" .config
    printf '%s\n' "$setting" >> .config
done < "$repo/config/r141.config"
make defconfig
for setting in CONFIG_TARGET_hisilicon_luofu_DEVICE_R141=y CONFIG_PACKAGE_luci=y CONFIG_PACKAGE_r141-amneziawg=y \
    CONFIG_BUSYBOX_CONFIG_STAT=y CONFIG_BUSYBOX_CONFIG_FEATURE_STAT_FORMAT=y; do
    grep -Fxq "$setting" .config || { echo "Missing after defconfig: $setting" >&2; exit 1; }
done
if [[ $action == build ]]; then
    echo "Building R141. Full log: $work/build.log"
    make_args=()
    if [[ -n ${DL_CACHE:-} ]]; then
        mkdir -p -- "$DL_CACHE"
        make_args+=("DL_DIR=$(realpath -- "$DL_CACHE")")
    fi
    if ! make "${make_args[@]}" -j"$jobs" V=s world > "$work/build.log" 2>&1; then
        tail -30 "$work/build.log" >&2
        exit 1
    fi

    kernel_build=(build_dir/target-*/linux-hisilicon_luofu)
    target=bin/targets/hisilicon/luofu
    kernel=${kernel_build[0]}/linux-5.10.201
    rootfs=${kernel_build[0]}/root.squashfs
    grep -Fxq CONFIG_TUN=y "$kernel/.config"
    python3 "$repo/scripts/verify.py" --dtb "$target/luofu.dtb" \
        --dtbo "$target/ac1200_spi_nor_wrt.dtbo" --kernel "$kernel/arch/arm/boot/uImage" --rootfs "$rootfs"

    mkdir -p "$work/artifacts"
    install -m 644 "$kernel/arch/arm/boot/uImage" "$work/artifacts/r141-kernel.uImage"
    install -m 644 "$rootfs" "$work/artifacts/r141-rootfs.squashfs"
    install -m 644 "$target/luofu.dtb" "$target/ac1200_spi_nor_wrt.dtbo" "$work/artifacts/"
    (
        cd "$work/artifacts"
        sha256sum r141-kernel.uImage r141-rootfs.squashfs luofu.dtb ac1200_spi_nor_wrt.dtbo > SHA256SUMS
    )
    echo "Verified development components: $work/artifacts"
fi
