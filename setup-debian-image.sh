#! /bin/bash
# SPDX-License-Identifier: MIT
#
# Create the image for IMAGE=debian without root rights.
#
# Usage: ./setup-debian-image.sh
#
# Requires mmdebstrap, uidmap, e2fsprogs (>= 1.47.1) and qemu-img. The
# current user needs subuid/subgid ranges for user namespaces.
#
# Settings can be overridden from the environment:
#   OUTPUT     image file (default: debian.qcow2)
#   SUITE      Debian release (default: trixie)
#   SIZE       size of the filesystem (default: 8G)
#   SSH_KEYS   file with public keys for root (default: keys from ssh-add -L)
#   AUTOLOGIN  1 to log in root automatically on the console
#   FORCE      1 to recreate an existing image

set -e

OUTPUT="${OUTPUT:-debian.qcow2}"
SUITE="${SUITE:-trixie}"
SIZE="${SIZE:-8G}"
AUTOLOGIN="${AUTOLOGIN:-0}"

PACKAGES=(
	# base system
	systemd-sysv dbus kmod iproute2 iputils-ping isc-dhcp-client
	openssh-server rng-tools5 less vim tcpdump trace-cmd ethtool
	# command execution for the test suite (virtio-serial)
	qemu-guest-agent
	# build batctl and other tools in the instance
	build-essential pkg-config flex bison
	libnl-3-dev libnl-genl-3-dev libcap-dev libelf-dev libdw-dev
	binutils-dev libunwind-dev libssl-dev libslang2-dev liblzma-dev
	libperl-dev
)

# called by mmdebstrap with the root directory of the new system
customize() {
	local root="$1"

	mkdir -p "$root"/host
	cat > "$root"/etc/fstab << "EOF"
host            /host   9p      trans=virtio,version=9p2000.L,posixacl,msize=524288 0 0
EOF

	# network setup and start of /host/test-init.sh
	mkdir -p "$root"/etc/boot.d
	cat > "$root"/etc/boot.d/test-init << "EOF"
#!/bin/sh

# 02:ba:de:af:fe:01 -> 1
NODE_ID="$((0x$(cut -d: -f6 /sys/class/net/enp0s1/address)))"
IP_PART="$((NODE_ID + 50))"
NODE_NR="$(printf "%02d" "$NODE_ID")"
ip addr add 192.168.251.${IP_PART}/24 dev enp0s1
ip link set up dev enp0s1
hostname "node"$NODE_NR
ip link set up dev lo
[ ! -x /host/test-init.sh ] || /host/test-init.sh
exit 0
EOF
	chmod a+x "$root"/etc/boot.d/test-init

	cat > "$root"/etc/rc.local << "EOF"
#!/bin/sh -e

if test -d /etc/boot.d ; then
	run-parts /etc/boot.d
fi
exit 0
EOF
	chmod a+x "$root"/etc/rc.local

	# root login without password
	sed -i 's/^root:[^:]*:/root::/' "$root"/etc/shadow

	if [ "${AUTOLOGIN}" = 1 ]; then
		mkdir -p "$root"/etc/systemd/system/serial-getty@hvc0.service.d
		cat > "$root"/etc/systemd/system/serial-getty@hvc0.service.d/autologin.conf << "EOF"
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root -s %I 115200,38400,9600 vt102
EOF
	fi

	mkdir -p "$root"/etc/systemd/journald.conf.d
	cat > "$root"/etc/systemd/journald.conf.d/storage.conf << "EOF"
[Journal]
Storage=volatile
EOF

	# prefer batctl from the shared path
	echo 'PATH="/host/batctl/:$PATH"' >> "$root"/etc/profile

	chroot "$root" systemctl enable fstrim.timer

	# generated on first boot of each instance
	rm -f "$root"/etc/machine-id "$root"/var/lib/dbus/machine-id
	rm -f "$root"/var/cache/apt/archives/*.deb
	rm -rf "$root"/var/lib/apt/lists/*
}

# mmdebstrap --mode=unshare maps the users of the new system to the
# subordinate IDs of the current user
check_subids() {
	local user uid file start missing=()

	if ! command -v newuidmap > /dev/null || ! command -v newgidmap > /dev/null; then
		echo "error: newuidmap or newgidmap not found, install the uidmap package" >&2
		exit 1
	fi

	user="$(id -un)"
	uid="$(id -u)"
	for file in /etc/subuid /etc/subgid; do
		if ! awk -F: -v user="${user}" -v uid="${uid}" \
			'$1 == user || $1 == uid { found = 1 } END { exit !found }' \
			"${file}" 2> /dev/null; then
			missing+=("${file}")
		fi
	done

	if [ "${#missing[@]}" = 0 ]; then
		return
	fi

	# first ID after all existing ranges
	start="$(cat /etc/subuid /etc/subgid 2> /dev/null | awk -F: '
		BEGIN { s = 100000 }
		NF >= 3 && $2 + $3 > s { s = $2 + $3 }
		END { print s }')"

	for file in "${missing[@]}"; do
		echo "error: no subordinate ID range for ${user} in ${file}" >&2
	done
	cat >&2 << EOF
mmdebstrap needs ranges in /etc/subuid and /etc/subgid to create the
image without root rights. Add them once as root:

  usermod --add-subuids ${start}-$((start + 65535)) --add-subgids ${start}-$((start + 65535)) ${user}
EOF
	exit 1
}

if [ "$1" = "--customize" ]; then
	customize "$2"
	exit 0
fi

if [ -e "${OUTPUT}" ] && [ "${FORCE}" != 1 ]; then
	echo "${OUTPUT} already exists, use FORCE=1 to recreate it"
	exit 0
fi

check_subids

tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

# the hooks run as root of a user namespace and need access to these
chmod 755 "${tmpdir}"
cp "$0" "${tmpdir}/customize.sh"
chmod 755 "${tmpdir}/customize.sh"

if [ -n "${SSH_KEYS}" ]; then
	cp "${SSH_KEYS}" "${tmpdir}/authorized_keys"
else
	ssh-add -L > "${tmpdir}/authorized_keys" 2>/dev/null || true
fi

keys_hook=()
if [ -s "${tmpdir}/authorized_keys" ]; then
	keys_hook=(
		"--customize-hook=mkdir -p \"\$1\"/root/.ssh"
		"--customize-hook=upload ${tmpdir}/authorized_keys /root/.ssh/authorized_keys"
	)
fi

mmdebstrap --mode=unshare \
	--include="$(IFS=,; echo "${PACKAGES[*]}")" \
	"--customize-hook=AUTOLOGIN=${AUTOLOGIN} ${tmpdir}/customize.sh --customize \"\$1\"" \
	"${keys_hook[@]}" \
	"${SUITE}" "${tmpdir}/rootfs.tar"

truncate -s "${SIZE}" "${tmpdir}/debian.img"
/usr/sbin/mkfs.ext4 -q -F -O ^has_journal -d "${tmpdir}/rootfs.tar" "${tmpdir}/debian.img"
qemu-img convert -c -f raw -O qcow2 "${tmpdir}/debian.img" "${OUTPUT}"
echo "created ${OUTPUT}"
