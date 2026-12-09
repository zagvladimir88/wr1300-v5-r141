#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 R141_ROOTFS DEBIAN_ARMMP_KERNEL_DEB" >&2
    exit 2
fi
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
rootfs=$(realpath -- "$1")
deb=$(realpath -- "$2")
echo "ddd1d8dd0c6beabb9eb96bcfab26549eb30c63331bae31de481ffae4af0e982a  $deb" | sha256sum --check --status
release=6.1.0-50-armmp
umask 077
work=$(mktemp -d)
kernel=$work/linux
pids=()
cleanup() {
    local pid
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || true; done
    for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
    rm -rf -- "$work"
}
trap cleanup EXIT
dpkg-deb -x "$deb" "$kernel"
root=$work/root
unsquashfs -no-progress -d "$root" "$rootfs" >/dev/null
mkdir -p "$root/lab/modules"
depmod -b "$kernel" "$release"
n=10
declare -A seen
for m in virtio_mmio virtio_net tun nft_ct nft_chain_nat nft_nat nft_masq nft_reject_inet nft_limit nft_log; do
    modprobe -d "$kernel" --set-version "$release" --show-depends "$m" > "$work/deps"
    while read -r op path; do
        [[ $op == insmod && -z ${seen[$path]-} ]] || continue
        # Cortex-A15 uses Debian's generic CRC32C implementation.
        [[ ${path##*/} == crc32-arm-ce.ko ]] && continue
        seen[$path]=yes
        cp "$path" "$root/lab/modules/$((n++))-$(basename "$path")"
    done < "$work/deps"
done
install -m 755 "$script_dir/testdata/router-init.sh" "$root/lab/init"
left=$(qemu-arm "$root/usr/bin/awg" genkey)
right=$(qemu-arm "$root/usr/bin/awg" genkey)
lpub=$(qemu-arm "$root/usr/bin/awg" pubkey <<<"$left")
rpub=$(qemu-arm "$root/usr/bin/awg" pubkey <<<"$right")
parameters='Jc = 3
Jmin = 18
Jmax = 64
S1 = 33
S2 = 51
H1 = 101
H2 = 102
H3 = 103
H4 = 104'
cat > "$root/lab/right.conf" <<EOF
[Interface]
PrivateKey = $right
ListenPort = 51820
$parameters
[Peer]
PublicKey = $lpub
Endpoint = 192.0.2.1:51820
AllowedIPs = 198.51.100.1/32
EOF
cat > "$root/etc/amneziawg/homevpn.conf" <<EOF
[Interface]
PrivateKey = $left
ListenPort = 51820
$parameters
[Peer]
PublicKey = $rpub
Endpoint = 192.0.2.2:51820
AllowedIPs = 0.0.0.0/0
EOF
cat > "$root/etc/config/network" <<'EOF'
config interface 'loopback'
    option device 'lo'
    option proto 'static'
    option ipaddr '127.0.0.1'
    option netmask '255.0.0.0'
config interface 'wan'
    option device 'rwan'
    option proto 'static'
    option ipaddr '192.0.2.1'
    option netmask '255.255.255.252'
config interface 'homevpn'
    option proto 'amneziawg'
    option auto '0'
    option underlay 'wan'
    list addresses '198.51.100.1/30'
    option route_allowed_ips '1'
config interface 'lan'
    option device 'rlan'
    option proto 'static'
    option ipaddr '192.168.10.1'
    option netmask '255.255.255.0'
EOF
cat > "$root/etc/config/firewall" <<'EOF'
config defaults
    option input 'ACCEPT'
    option output 'ACCEPT'
    option forward 'DROP'
config zone
    option name 'lan'
    list network 'lan'
    option input 'ACCEPT'
    option output 'ACCEPT'
    option forward 'DROP'
config zone
    option name 'vpn'
    list network 'homevpn'
    option input 'ACCEPT'
    option output 'ACCEPT'
    option forward 'DROP'
    option masq '1'
config forwarding
    option src 'lan'
    option dest 'vpn'
EOF
(cd "$root"; find . -print0 | cpio --null -o -H newc --quiet | gzip -1 > "$work/initrd")
vm=(qemu-system-arm -M virt -cpu cortex-a15 -m 256 -display none -serial stdio -monitor none -no-reboot -kernel "$kernel/boot/vmlinuz-$release" -initrd "$work/initrd")
link_args() {
    local id=$1 local_name=$2 remote_name=$3 mac=$4
    net+=(-device "virtio-net-device,netdev=$id,mac=52:54:00:11:22:$mac"
        -netdev "dgram,id=$id,local.type=unix,local.path=$work/$local_name.sock,remote.type=unix,remote.path=$work/$remote_name.sock")
}
for role in right client left; do
    net=()
    case $role in
        right) link_args wan peer rwan 02 ;;
        client) link_args lan client rlan 04 ;;
        left) link_args wan rwan peer 01; link_args lan rlan client 03 ;;
    esac
    timeout 110 "${vm[@]}" "${net[@]}" -append "console=ttyAMA0 rdinit=/lab/init loglevel=3 $role" > "$work/$role.log" 2>&1 &
    pids+=("$!")
done
wait "${pids[2]}" || true
for role in right client left; do tail -20 "$work/$role.log"; done
grep -q '^R141_CLIENT_PASS' "$work/client.log"
grep -q '^R141_WAN_FALLBACK_BLOCKED' "$work/client.log"
grep -q '^R141_NETIFD_PASS' "$work/left.log"
