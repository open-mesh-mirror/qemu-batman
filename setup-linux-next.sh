#! /bin/bash
# SPDX-License-Identifier: MIT
#
# Clone (when missing), configure and build the linux-next kernel for
# the Debian image.
#
# Usage: ./setup-linux-next.sh [EXTRA_FRAGMENT...]
#
# The configuration is allnoconfig + kvm_guest.config + kernel.config +
# the optional extra fragments, e.g. kernel-kcsan.config. An existing
# tree is not updated.
#
# Settings can be overridden from the environment:
#   KERNEL_DIR  kernel source directory (default: linux-next)
#   KERNEL_GIT  repository to clone from (default: linux-next on kernel.org)
#   REFERENCE   local kernel repository to share objects with when cloning
#   DEPTH       create a shallow clone with this depth

set -e

KERNEL_DIR="${KERNEL_DIR:-linux-next}"
KERNEL_GIT="${KERNEL_GIT:-https://git.kernel.org/pub/scm/linux/kernel/git/next/linux-next.git}"
TOPDIR="$(dirname "$(realpath "$0")")"

fragments=("${TOPDIR}/kernel.config")
for fragment in "$@"; do
	fragments+=("$(realpath "${fragment}")")
done

if [ ! -d "${KERNEL_DIR}" ]; then
	clone_args=()
	if [ -n "${REFERENCE}" ]; then
		clone_args+=(--reference-if-able "${REFERENCE}" --dissociate)
	fi
	if [ -n "${DEPTH}" ]; then
		clone_args+=(--depth "${DEPTH}")
	fi
	git clone "${clone_args[@]}" "${KERNEL_GIT}" "${KERNEL_DIR}"
fi

cd "${KERNEL_DIR}"

log="$(mktemp)"
trap 'rm -f "${log}"' EXIT

scripts/kconfig/merge_config.sh -n kernel/configs/kvm_guest.config \
	"${fragments[@]}" > "${log}" 2>&1 || {
	cat "${log}" >&2
	exit 1
}

# kvm_guest.config also contains options for other architectures. Only
# check the options which were requested by our fragments.
missing=0
for cfg in $(sed -n 's/^\(WARNING: \)\{0,1\}Value requested for \(CONFIG_[A-Za-z0-9_]*\) not in final .config$/\2/p' "${log}"); do
	if grep -qE "^(${cfg}=|# ${cfg} is not set)" "${fragments[@]}"; then
		grep -A 2 "Value requested for ${cfg} not" "${log}" >&2
		missing=1
	fi
done
if [ "${missing}" != 0 ]; then
	echo "options from the fragments are not in the final .config" >&2
	exit 1
fi

make -j"$(nproc)" all
echo "kernel: ${KERNEL_DIR}/arch/x86/boot/bzImage"
