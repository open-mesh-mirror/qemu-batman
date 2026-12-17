#! /bin/sh
# SPDX-License-Identifier: MIT
#
# Create the virtual network for the instances.
#
# NETWORK=tap (default)
#   Bridge br-qemu with one tap interface per instance. Needs root
#   rights. Existing interfaces are kept. The script can therefore be
#   started again after NUM_SESSIONS was increased.
#
# NETWORK=vde
#   One vde_switch per instance and one wirefilter per link between two
#   instances. Needs vde from setup-vde.sh but no root rights. Switches
#   and links from an earlier start are stopped first.
#
#   The links are configured in VDE_LINKS. Each link is "A B" followed by
#   optional wirefilter options (e.g. "-l 60" for 60% loss). Links are
#   separated by ";". Default: chain 1-2-3-...
#
#     VDE_LINKS="1 2; 2 3; 1 3 -l 60"
#
# NETWORK=mcast
#   Nothing to set up.
#
# NUM_SESSIONS, NETWORK and VDE_LINKS are taken from the environment or
# run.conf like in run.sh.

set -e

if [ -r run.conf ]; then
	. ./run.conf
fi

USER="$(whoami)"
BRIDGE=br-qemu
NUM_SESSIONS="${NUM_SESSIONS:-3}"
NETWORK="${NETWORK:-tap}"
VDE_BIN="${VDE_BIN:-vde/bin}"
VDE_STATE="$(pwd)/machines/vde"

setup_tap() {
	if [ ! -e "/sys/class/net/${BRIDGE}" ]; then
		sudo ip link add "${BRIDGE}" type bridge
	fi

	for i in $(seq 1 "${NUM_SESSIONS}"); do
		if [ ! -e "/sys/class/net/tap$i" ]; then
			sudo ip tuntap add dev tap$i mode tap user "$USER"
		fi
		sudo ip link set tap$i up
		sudo ip link set tap$i master "${BRIDGE}"
	done

	sudo ip link set "${BRIDGE}" up
	sudo ip addr replace 192.168.251.1/24 dev "${BRIDGE}"
}

stop_vde() {
	for pidfile in "${VDE_STATE}"/*.pid; do
		[ -e "${pidfile}" ] || continue
		kill "$(cat "${pidfile}")" 2>/dev/null || true
	done
	rm -rf "${VDE_STATE}"
}

setup_vde() {
	if [ ! -x "${VDE_BIN}/vde_switch" ]; then
		echo "${VDE_BIN}/vde_switch is missing, create it with ./setup-vde.sh" >&2
		exit 1
	fi

	stop_vde
	mkdir -p "${VDE_STATE}"

	# port 1 is reserved for the instance and is the only port with
	# colour 1. Packets are only forwarded between different colours:
	# instance -> links and links -> instance, but never link -> link
	cat > "${VDE_STATE}/colourful.rc" << EOF
port/setcolourful 1
port/create 1
port/setcolour 1 1
EOF

	for i in $(seq 1 "${NUM_SESSIONS}"); do
		"${VDE_BIN}/vde_switch" --daemon --hub \
			--sock "${VDE_STATE}/switch$i.ctl" \
			--mgmt "${VDE_STATE}/switch$i.mgmt" \
			--pidfile "${VDE_STATE}/switch$i.pid" \
			--rcfile "${VDE_STATE}/colourful.rc"
	done

	if [ -z "${VDE_LINKS}" ]; then
		VDE_LINKS=""
		for i in $(seq 2 "${NUM_SESSIONS}"); do
			VDE_LINKS="${VDE_LINKS}$((i - 1)) $i;"
		done
	fi

	echo "${VDE_LINKS}" | tr ';' '\n' | while read -r a b options; do
		[ -n "$a" ] || continue
		# shellcheck disable=SC2086
		"${VDE_BIN}/wirefilter" --daemon \
			--pidfile "${VDE_STATE}/wirefilter-$a-$b.pid" \
			-v "${VDE_STATE}/switch$a.ctl:${VDE_STATE}/switch$b.ctl" \
			${options}
		echo "link $a <-> $b ${options}"
	done
}

case "${NETWORK}" in
tap)
	setup_tap
	;;
vde)
	setup_vde
	;;
mcast)
	echo "NETWORK=mcast needs no setup"
	;;
*)
	echo "unknown NETWORK ${NETWORK}" >&2
	exit 1
	;;
esac
