#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
mount -t devtmpfs devtmpfs /dev
exec </dev/console >/dev/console 2>&1
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /tmp
mkdir -p /var/run/ubus /var/lock /dev/net
set -e
trap 'echo R141_GUEST_EXIT; poweroff -f' EXIT
mkdir -p "/lib/modules/$(uname -r)"
for m in /lab/modules/*; do
    name=${m##*/}
    cp "$m" "/lib/modules/$(uname -r)/${name#*-}"
    insmod "/lib/modules/$(uname -r)/${name#*-}"
done
ip link set lo up
if grep -qw client /proc/cmdline; then
    ip addr add 192.168.10.2/24 dev eth0
    ip link set eth0 up
    ip route add default via 192.168.10.1
    for i in $(seq 1 45); do ping -q -c 1 -W 1 203.0.113.1 >/dev/null 2>&1 && break; sleep 1; done
    ping -q -c 2 -W 2 203.0.113.1
    echo R141_CLIENT_PASS
    ip addr add 192.168.10.3/32 dev eth0
    # The router adds .4 after teardown. Check its WAN peer stays unreachable from LAN.
    for i in $(seq 1 25); do ping -q -c 1 -W 1 192.168.10.4 >/dev/null 2>&1 && break; sleep 1; done
    ping -q -c 1 -W 2 192.168.10.4
    if ping -q -c 2 -W 2 192.0.2.2; then exit 1; fi
    echo R141_WAN_FALLBACK_BLOCKED
    ip addr add 192.168.10.5/32 dev eth0
    sleep 120
    exit 0
fi
if grep -qw right /proc/cmdline; then
    ip addr add 192.0.2.2/30 dev eth0
    ip link set eth0 up
    ip route add 192.168.10.0/24 via 192.0.2.1
    /usr/bin/amneziawg-go -f peer >/tmp/peer.log 2>&1 &
    for i in $(seq 1 10); do awg show peer public-key >/dev/null 2>&1 && break; sleep 1; done
    awg setconf peer /lab/right.conf
    ip addr add 198.51.100.2/30 dev peer
    ip addr add 203.0.113.1/32 dev lo
    ip link set peer up
    echo R141_PEER_READY
    sleep 120
    exit 0
fi
for nic in /sys/class/net/eth*; do
    case "$(cat "$nic/address")" in
        52:54:00:11:22:01) ip link set "${nic##*/}" name rwan ;;
        52:54:00:11:22:03) ip link set "${nic##*/}" name rlan ;;
    esac
done
echo 1 >/proc/sys/net/ipv4/ip_forward
/sbin/ubusd &
sleep 1
/sbin/netifd >/tmp/netifd.log 2>&1 &
sleep 2
ubus -t 3 call network.interface.wan status
for i in $(seq 1 10); do ping -q -c 1 -W 1 192.0.2.2 >/dev/null && break; sleep 1; done
ubus -t 5 call network.interface.homevpn up
for i in $(seq 1 15); do
    ip addr show dev awg_homevpn 2>/dev/null | grep -q 198.51.100.1/30 && break
    sleep 1
done
ip addr show
ip route show
tail -15 /tmp/netifd.log
ubus -t 5 call network.interface.homevpn status
ip route get 192.0.2.2 | grep 'dev rwan'
ip route get 203.0.113.1 | grep 'dev awg_homevpn'
ping -q -c 2 -W 3 198.51.100.2
fw4 start
nft list chain inet fw4 srcnat_vpn | grep masquerade
for i in $(seq 1 30); do ping -q -c 1 -W 1 192.168.10.3 >/dev/null && break; sleep 1; done
ping -q -c 1 -W 2 192.168.10.3
ubus -t 5 call network.interface.homevpn down
for i in $(seq 1 10); do ip link show dev awg_homevpn >/dev/null 2>&1 || break; sleep 1; done
if ip link show dev awg_homevpn >/dev/null 2>&1; then exit 1; fi
ping -q -c 1 -W 2 192.0.2.2
ip addr add 192.168.10.4/32 dev rlan
for i in $(seq 1 20); do ping -q -c 1 -W 1 192.168.10.5 >/dev/null 2>&1 && break; sleep 1; done
ping -q -c 1 -W 2 192.168.10.5
echo R141_NETIFD_PASS
