#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
[ -n "$INCLUDE_ONLY" ] || {
	. /lib/functions.sh
	. ../netifd-proto.sh
	init_proto "$@"
}

proto_amneziawg_init_config() {
	no_device=1
	available=1
	proto_config_add_array addresses
	proto_config_add_int mtu
	proto_config_add_string underlay
	proto_config_add_boolean route_allowed_ips
}

proto_amneziawg_setup() {
	local config="$1" iface="awg_$1"
	local addresses mtu underlay route_allowed_ips
	local conf mode endpoints allowed address ip prefix endpoint attempt

	case "$config" in
		''|*[!a-zA-Z0-9_]*|????????????*)
			proto_notify_error "$config" INVALID_INTERFACE_NAME
			return 1
			;;
	esac
	json_get_vars mtu underlay route_allowed_ips
	json_get_values addresses addresses
	conf="/etc/amneziawg/$config.conf"
	mode=$(stat -c '%u:%a' "$conf" 2>/dev/null)
	if [ ! -f "$conf" ] || [ -L "$conf" ] || { [ "$mode" != '0:600' ] && [ "$mode" != '0:400' ]; }; then
		proto_notify_error "$config" PROFILE_MISSING_OR_INSECURE
		return 1
	fi
	if [ ! -c /dev/net/tun ]; then
		proto_notify_error "$config" NO_TUN_DEVICE
		return 1
	fi
	if ! proto_run_command "$config" /usr/bin/amneziawg-go -f "$iface"; then
		proto_notify_error "$config" DAEMON_START_FAILED
		return 1
	fi
	for attempt in 1 2 3 4 5; do
		/usr/bin/awg show "$iface" public-key >/dev/null 2>&1 && break
		sleep 1
	done
	if ! WG_ENDPOINT_RESOLUTION_RETRIES=0 /usr/bin/awg setconf "$iface" "$conf" >/dev/null 2>&1 ||
	   ! ip link set dev "$iface" mtu "${mtu:-1420}" up; then
		proto_kill_command "$config"
		proto_notify_error "$config" PROFILE_REJECTED
		return 1
	fi

	# Pin the resolved outer UDP destinations to the physical uplink before adding routes.
	endpoints=$(/usr/bin/awg show "$iface" endpoints | awk '$2 != "(none)" { print $2 }')
	for endpoint in $endpoints; do
		case "$endpoint" in
			\[*\]:*) ip=${endpoint%\]:*}; ip=${ip#\[} ;;
			*) ip=${endpoint%:*} ;;
		esac
		if ! proto_add_host_dependency "$config" "$ip" "$underlay"; then
			proto_kill_command "$config"
			proto_notify_error "$config" UPLINK_ROUTE_UNAVAILABLE
			return 1
		fi
	done

	proto_init_update "$iface" 1
	for address in $addresses; do
		ip=${address%/*}
		prefix=${address#*/}
		case "$ip" in
			*:* ) proto_add_ipv6_address "$ip" "$prefix" ;;
			* ) proto_add_ipv4_address "$ip" "$prefix" ;;
		esac
	done
	if [ "$route_allowed_ips" = 1 ]; then
		allowed=$(/usr/bin/awg show "$iface" allowed-ips | awk '{ $1=""; print }')
		for address in $allowed; do
			case "$address" in
				0.0.0.0/0)
					proto_add_ipv4_route 0.0.0.0 1
					proto_add_ipv4_route 128.0.0.0 1
					;;
				::/0)
					proto_add_ipv6_route :: 1
					proto_add_ipv6_route 8000:: 1
					;;
				*:*/[0-9]*) proto_add_ipv6_route "${address%/*}" "${address#*/}" ;;
				*/[0-9]*) proto_add_ipv4_route "${address%/*}" "${address#*/}" ;;
			esac
		done
	fi
	proto_send_update "$config"
}

proto_amneziawg_teardown() {
	proto_kill_command "$1"
}

[ -n "$INCLUDE_ONLY" ] || add_protocol amneziawg
