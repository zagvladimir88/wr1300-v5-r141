#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail

work=$(realpath -m -- "$1")
cross=$2
jobs=$3
mkdir -p "$work/bin"
cd "$work"

fetch() {
    local name=$1 revision=$2 digest=$3 archive=$1-$2.tar.gz
    if [[ ! -f $archive ]]; then
        curl --fail --location --silent --show-error --retry 3 \
            --output "$archive.part" "https://codeload.github.com/amnezia-vpn/$name/tar.gz/$revision"
        printf '%s  %s\n' "$digest" "$archive.part" | sha256sum --check
        mv -- "$archive.part" "$archive"
    fi
    printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
    tar -xzf "$archive" --no-same-owner --no-same-permissions
}

go_commit=08fe3d33bbb116be09a6183d02609311b8b0c9e8
tools_commit=ee0f0a9aa34ff0a0da4b3433b9512781cfe02843
fetch amneziawg-go "$go_commit" e33d8a62928222592df23b75356d79e0ea6b590943cbe3a4cfcdf9c357bb416e
fetch amneziawg-tools "$tools_commit" 22438f231d39ea27e4bdc69707ec3103357f3cecc9ad3eecba18a61e5b39c9b9

(
    cd "amneziawg-go-$go_commit"
    GOTOOLCHAIN=go1.25.11 CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=7,softfloat \
        go build -mod=readonly -trimpath -buildvcs=false -ldflags='-s -w' -o "$work/bin/amneziawg-go" .
)
make -C "amneziawg-tools-$tools_commit/src" clean
make -C "amneziawg-tools-$tools_commit/src" -j"$jobs" PLATFORM=linux CC="${cross}gcc" \
    LDFLAGS='-static -s' RUNSTATEDIR=/var/run
install -m 755 "amneziawg-tools-$tools_commit/src/wg" bin/awg

qemu-arm -cpu cortex-a9 bin/amneziawg-go --version
qemu-arm -cpu cortex-a9 bin/awg --version
sha256sum bin/amneziawg-go bin/awg > bin/SHA256SUMS
