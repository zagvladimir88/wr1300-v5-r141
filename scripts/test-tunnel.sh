#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
umask 077

if [[ $# != 1 || $EUID != 0 ]]; then
    echo "Usage: sudo bash $0 PATH_TO_LOCALLY_BUILT_ROOTFS.squashfs" >&2
    exit 2
fi
rootfs=$(realpath -- "$1")
work=$(mktemp -d)
left=r141a-$$
right=r141b-$$
left_pid=
right_pid=
cleanup() {
    local pid
    for pid in "$left_pid" "$right_pid"; do
        if [[ -n $pid ]]; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
        fi
    done
    ip netns del "$left" 2>/dev/null || true
    ip netns del "$right" 2>/dev/null || true
    rm -f -- "$work"/{awg,amneziawg-go,left.conf,right.conf,left.log,right.log}
    rmdir -- "$work"
}
trap cleanup EXIT
for binary in awg amneziawg-go; do
    unsquashfs -cat "$rootfs" "usr/bin/$binary" > "$work/$binary"
    chmod 700 "$work/$binary"
done

run() {
    local namespace=$1
    shift
    ip netns exec "$namespace" qemu-arm -cpu cortex-a9 "$@"
}

ip netns add "$left"
ip netns add "$right"
ip link add underlay netns "$left" type veth peer name underlay netns "$right"
ip -n "$left" addr add 192.0.2.1/30 dev underlay
ip -n "$right" addr add 192.0.2.2/30 dev underlay
ip -n "$left" link set underlay up
ip -n "$right" link set underlay up

left_key=$(run "$left" "$work/awg" genkey)
right_key=$(run "$right" "$work/awg" genkey)
left_pub=$(run "$left" "$work/awg" pubkey <<<"$left_key")
right_pub=$(run "$right" "$work/awg" pubkey <<<"$right_key")
cat > "$work/left.conf" <<EOF
[Interface]
PrivateKey = $left_key
ListenPort = 51820
[Peer]
PublicKey = $right_pub
Endpoint = 192.0.2.2:51820
AllowedIPs = 198.51.100.2/32
EOF
cat > "$work/right.conf" <<EOF
[Interface]
PrivateKey = $right_key
ListenPort = 51820
[Peer]
PublicKey = $left_pub
Endpoint = 192.0.2.1:51820
AllowedIPs = 198.51.100.1/32
EOF

# Launch directly so cleanup can terminate the actual emulator processes.
GOMAXPROCS=2 ip netns exec "$left" qemu-arm -cpu cortex-a9 "$work/amneziawg-go" -f "$left" > "$work/left.log" 2>&1 &
left_pid=$!
GOMAXPROCS=2 ip netns exec "$right" qemu-arm -cpu cortex-a9 "$work/amneziawg-go" -f "$right" > "$work/right.log" 2>&1 &
right_pid=$!
for attempt in {1..20}; do
    if run "$left" "$work/awg" show "$left" public-key >/dev/null 2>&1 &&
       run "$right" "$work/awg" show "$right" public-key >/dev/null 2>&1; then
        break
    fi
    sleep .25
done
run "$left" "$work/awg" setconf "$left" "$work/left.conf"
run "$right" "$work/awg" setconf "$right" "$work/right.conf"
ip -n "$left" addr add 198.51.100.1/30 dev "$left"
ip -n "$right" addr add 198.51.100.2/30 dev "$right"
ip -n "$left" link set "$left" up
ip -n "$right" link set "$right" up
ip netns exec "$left" ping -c 2 -W 2 198.51.100.2
ip netns exec "$right" ping -c 2 -W 2 198.51.100.1
