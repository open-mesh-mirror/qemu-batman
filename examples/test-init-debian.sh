#! /bin/sh
# SPDX-License-Identifier: MIT
#
# Example for the Kernel hacking Debian image (IMAGE=debian).
# Copy it to test-init.sh in the shared path.

# 02:ba:de:af:fe:01 -> 1
NODE_ID=$((0x$(cut -d: -f6 /sys/class/net/enp0s1/address)))

setup() {
	## Simple batman-adv setup

	rmmod batman-adv || true
	insmod /host/batman-adv/net/batman-adv/batman-adv.ko
	ip link add bat0 type batadv
	ip link set up dev bat0
	ip link set down dev enp0s1
	ip link set master bat0 dev enp0s1
	ip link set up dev enp0s1
	ip addr add 10.0.0.$NODE_ID/24 dev bat0

	#batctl routing_algo BATMAN_IV
	#batctl if add eth0
	#batctl it 5000
	#ip link set up dev eth0
	#ip link set up dev bat0
}

# only executed in batch mode
run_test() {
	for node in $(seq 1 "$(cat /host/machines/batch)"); do
		# give the mesh some time to come up
		for i in $(seq 1 30); do
			ping -c 1 -W 1 10.0.0.$node >/dev/null && break
			sleep 1
		done
		ping -c 1 -W 1 10.0.0.$node
	done
}

# wait until all instances reached this point
barrier() {
	touch /host/machines/barrier-$1-$NODE_ID
	while [ "$(ls /host/machines/barrier-$1-* | wc -l)" -lt "$(cat /host/machines/batch)" ]; do
		sleep 1
	done
}

if [ -e /host/machines/batch ]; then
	(set -e; setup; run_test)
	rc=$?
	barrier done
	echo "TEST-RESULT: $rc" > /dev/console
	sync
	poweroff -f
fi

set -e
setup
