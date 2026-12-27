#! /bin/bash
# SPDX-License-Identifier: MIT
#
# Start the virtual instances.
#
# Interactive (default), inside a screen session:
#   ./run.sh
#
# Batch, e.g. for automated tests:
#   BATCH=1 ./run.sh
#
# Settings can be overridden from the environment, e.g.
#   IMAGE=debian KERNEL=build/arch/x86/boot/bzImage NUM_SESSIONS=2 BATCH=1 ./run.sh
#
# Local defaults can be stored in run.conf. The environment still has
# priority when they are set like this:
#   : "${IMAGE:=debian}"

if [ -r run.conf ]; then
	. ./run.conf
fi

SHARED_PATH="${SHARED_PATH:-$(pwd)}"
NUM_SESSIONS="${NUM_SESSIONS:-3}"
IMAGE="${IMAGE:-openwrt}"
KERNEL="${KERNEL:-linux-next/arch/x86/boot/bzImage}"
QBOOT="${QBOOT:-qboot/build/bios.bin}"
# tap: bridge from setup-network.sh (needs root once)
# vde: vde_switch + wirefilter links from setup-network.sh, no root needed
# mcast: QEMU multicast hub on the host loopback, no root needed
NETWORK="${NETWORK:-tap}"
BATCH="${BATCH:-0}"
TIMEOUT="${TIMEOUT:-300}"
# fail a batch run when the console log contains one of these
SPLAT_REGEX="${SPLAT_REGEX:-BUG:|WARNING:|Oops|Kernel panic|KASAN:|UBSAN:|KCSAN:|unreferenced object|INFO: task .* blocked|possible recursive locking|circular locking|unregister_netdevice: waiting|detected (expedited )?stall|turning off the locking correctness validator}"

BOOTARGS=()
case "${IMAGE}" in
openwrt)
	BASE_IMG="${BASE_IMG:-openwrt-x86-64-combined-ext4.img}"
	BOOTARGS+=("-serial" "chardev:charconsole0")
	;;
debian)
	BASE_IMG="${BASE_IMG:-debian.qcow2}"
	BOOTARGS+=("-bios" "${QBOOT}")
	BOOTARGS+=("-kernel" "${KERNEL}")
	BOOTARGS+=("-append" "root=/dev/sda rw console=hvc0 nokaslr tsc=reliable no_timer_check noreplace-smp rootfstype=ext4 rcupdate.rcu_expedited=1 reboot=t pci=lastbus=0 i8042.direct=1 i8042.dumbkbd=1 i8042.nopnp=1 i8042.noaux=1 no_hash_pointers")
	BOOTARGS+=("-device" "virtconsole,chardev=charconsole0,id=console0")
	;;
*)
	echo "unknown IMAGE ${IMAGE}" >&2
	exit 1
	;;
esac

# fail before any instance was started
missing() {
	echo "$1 is missing, create it with $2" >&2
	exit 1
}

if [ ! -e "${BASE_IMG}" ]; then
	case "${IMAGE}" in
	openwrt) missing "${BASE_IMG}" "an OpenWrt x86-64 build" ;;
	debian) missing "${BASE_IMG}" "./setup-debian-image.sh" ;;
	esac
fi
# OpenWrt x86 images can also be VMDK or qcow2, despite the .img suffix
BASE_IMG_FMT="${BASE_IMG_FMT:-$(qemu-img info "${BASE_IMG}" | sed -n 's/^file format: //p')}"
if [ -z "${BASE_IMG_FMT}" ]; then
	echo "cannot detect the format of ${BASE_IMG}, set BASE_IMG_FMT" >&2
	exit 1
fi
if [ "${IMAGE}" = debian ]; then
	[ -e "${KERNEL}" ] || missing "${KERNEL}" "./setup-linux-next.sh"
	[ -e "${QBOOT}" ] || missing "${QBOOT}" "./setup-qboot.sh"
fi

if [ "${BATCH}" = 0 ] && [ -z "${STY}" ]; then
	echo "must be started inside a screen session (or use BATCH=1)" >&2
	exit 1
fi

if [ "${NETWORK}" = tap ]; then
	for i in $(seq 1 "${NUM_SESSIONS}"); do
		if [ ! -e "/sys/class/net/tap${i}" ]; then
			echo "setup-network.sh must be started first to create tap$i interface (or use NETWORK=mcast)" >&2
			exit 1
		fi
	done
fi

if [ "${NETWORK}" = vde ]; then
	for i in $(seq 1 "${NUM_SESSIONS}"); do
		if [ ! -S "machines/vde/switch$i.ctl/ctl" ]; then
			echo "NETWORK=vde ./setup-network.sh must be started first to create switch$i" >&2
			exit 1
		fi
	done
fi

mkdir -p machines
chattr +C machines 2>/dev/null || true
rm -f machines/batch machines/barrier-* machines/console*.log machines/*.sock

if [ "${BATCH}" != 0 ]; then
	# tells test-init.sh in the guests to run the test and power off
	echo "${NUM_SESSIONS}" > machines/batch
fi

pids=()
for i in $(seq 1 "${NUM_SESSIONS}"); do
	twodigit_id="$(echo $i|awk '{ printf "%02X", $1 }')"
	mac=02:ba:de:af:fe:"${twodigit_id}"

	case "${NETWORK}" in
	tap)
		MESH_NIC="tap,ifname=tap$i,script=no,downscript=no,model=virtio,mac=${mac}"
		;;
	mcast)
		MESH_NIC="socket,mcast=230.0.0.1:1234,localaddr=127.0.0.1,model=virtio,mac=${mac}"
		;;
	vde)
		MESH_NIC="vde,sock=$(pwd)/machines/vde/switch$i.ctl,port=1,model=virtio,mac=${mac}"
		;;
	*)
		echo "unknown NETWORK ${NETWORK}" >&2
		exit 1
		;;
	esac

	if [ "${BATCH}" = 0 ]; then
		# console + monitor on the tty of the screen window
		CONSOLE=("-chardev" "stdio,id=charconsole0,mux=on,signal=off,logfile=machines/console$i.log"
			 "-mon" "chardev=charconsole0,mode=readline")
		LAUNCH=(screen)
	else
		# console on a socket, attach with:
		#   socat -,raw,echo=0,escape=0x1d UNIX-CONNECT:machines/console1.sock
		CONSOLE=("-chardev" "socket,id=charconsole0,path=machines/console$i.sock,server=on,wait=off,logfile=machines/console$i.log"
			 "-no-reboot"
			 "-device" "pvpanic" "-action" "panic=exit-failure")
		LAUNCH=(timeout "${TIMEOUT}")
	fi

	qemu-img create -q -b "$(realpath "${BASE_IMG}")" -f qcow2 -F "${BASE_IMG_FMT}" machines/root.cow$i
	"${LAUNCH[@]}" qemu-system-x86_64 -enable-kvm -name "instance${i}" \
		-display none -no-user-config -nodefaults \
		-m 512M,maxmem=2G,slots=2 -device virtio-balloon \
		-cpu host -smp 2 -machine q35,accel=kvm,usb=off,dump-guest-core=off \
		-device virtio-scsi-pci \
		-device scsi-hd,drive=drive0 \
		-drive file=machines/root.cow$i,if=none,id=drive0,cache=unsafe,discard=unmap \
		-nic "${MESH_NIC}" \
		-nic user,model=virtio,mac=06:ba:de:af:fe:"${twodigit_id}" \
		-virtfs local,path="${SHARED_PATH}",security_model=none,mount_tag=host \
		-gdb tcp:127.0.0.1:$((23000+$i)) \
		-device virtio-rng \
		-device virtio-serial,id=virtio-serial \
		-monitor unix:machines/monitor$i.sock,server=on,wait=off \
		"${CONSOLE[@]}" \
		"${BOOTARGS[@]}" &
	pids+=($!)
	sleep 1
done

if [ "${BATCH}" = 0 ]; then
	wait
	exit 0
fi

# collect exit codes; a failed instance stops all others
declare -A rcs
stopped=""
for _ in "${pids[@]}"; do
	wait -n -p pid
	rc=$?
	for i in $(seq 1 "${NUM_SESSIONS}"); do
		[ "${pids[$((i - 1))]}" = "$pid" ] && rcs[$i]=$rc
	done
	if [ "$rc" != 0 ] && [ -z "$stopped" ]; then
		stopped="$pid"
		for p in "${pids[@]}"; do
			kill "$p" 2>/dev/null
		done
	fi
done

ret=0
for i in $(seq 1 "${NUM_SESSIONS}"); do
	rc="${rcs[$i]}"
	log=machines/console$i.log
	result="$(sed -n 's/.*TEST-RESULT: \([0-9]*\).*/\1/p' "$log" | tail -n 1)"

	if [ -n "$stopped" ] && [ "${pids[$((i - 1))]}" != "$stopped" ] && [ -z "$result" ]; then
		echo "instance$i: STOPPED (other instance failed)"
		ret=1
	elif [ "$rc" = 124 ]; then
		echo "instance$i: FAIL (timeout after ${TIMEOUT}s)"
		ret=1
	elif [ "$rc" != 0 ]; then
		echo "instance$i: FAIL (qemu exit code $rc, guest panic?)"
		ret=1
	elif [ -z "$result" ]; then
		echo "instance$i: FAIL (no TEST-RESULT line)"
		ret=1
	elif [ "$result" != 0 ]; then
		echo "instance$i: FAIL (TEST-RESULT: $result)"
		ret=1
	elif grep -qE "${SPLAT_REGEX}" "$log"; then
		echo "instance$i: FAIL (kernel splat)"
		ret=1
	else
		echo "instance$i: OK"
	fi
	grep -E "${SPLAT_REGEX}" "$log" | head -n 5 | sed "s/^/instance$i: /"
done

rm -f machines/batch
echo "console logs: machines/console*.log"
exit "$ret"
