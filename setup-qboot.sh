#! /bin/sh
# SPDX-License-Identifier: MIT
#
# Clone (when missing) and build qboot, the firmware for IMAGE=debian.
#
# Settings can be overridden from the environment:
#   QBOOT_DIR  qboot source directory (default: qboot)
#   QBOOT_GIT  repository to clone from

set -e

QBOOT_DIR="${QBOOT_DIR:-qboot}"
QBOOT_GIT="${QBOOT_GIT:-https://github.com/bonzini/qboot.git}"

if [ ! -d "${QBOOT_DIR}" ]; then
	git clone "${QBOOT_GIT}" "${QBOOT_DIR}"
fi

cd "${QBOOT_DIR}"
if [ ! -d build ]; then
	meson setup build
fi
ninja -C build
echo "firmware: ${QBOOT_DIR}/build/bios.bin"
