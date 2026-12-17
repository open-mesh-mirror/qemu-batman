#! /bin/sh
# SPDX-License-Identifier: MIT
#
# Create the bridge br-qemu with one tap interface per instance.
#
# NUM_SESSIONS is taken from the environment or run.conf like in run.sh.
# Existing interfaces are kept. The script can therefore be started again
# after NUM_SESSIONS was increased.

if [ -r run.conf ]; then
	. ./run.conf
fi

USER="$(whoami)"
BRIDGE=br-qemu
NUM_SESSIONS="${NUM_SESSIONS:-3}"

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
