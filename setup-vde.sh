#! /bin/sh
# SPDX-License-Identifier: MIT
#
# Clone (when missing), patch and build vde-2 for NETWORK=vde.
#
# The vde_switch from the distributions doesn't support coloured ports.
# They are required to connect the switches of the instances with
# wirefilter without creating a single broadcast domain. The patches
# are in patches/vde-2/.
#
# Settings can be overridden from the environment:
#   VDE_DIR  vde-2 source directory (default: vde-2)
#   VDE_GIT  repository to clone from
#   VDE_REF  commit the patches are applied to
#   FORCE    1 to build again when vde/ already exists

set -e

VDE_DIR="${VDE_DIR:-vde-2}"
VDE_GIT="${VDE_GIT:-https://github.com/virtualsquare/vde-2.git}"
VDE_REF="${VDE_REF:-51f387bbe32cedd4e86d8aeee4bb815a37a31577}"
TOPDIR="$(dirname "$(realpath "$0")")"
PREFIX="${TOPDIR}/vde"

if [ -x "${PREFIX}/bin/vde_switch" ] && [ "${FORCE}" != 1 ]; then
	echo "${PREFIX} already exists, use FORCE=1 to build it again"
	exit 0
fi

if [ ! -d "${VDE_DIR}" ]; then
	git clone "${VDE_GIT}" "${VDE_DIR}"
fi

cd "${VDE_DIR}"
if ! git merge-base --is-ancestor "${VDE_REF}" HEAD 2>/dev/null ||
   ! grep -q COLOUR_ALLOWED src/vde_switch/port.c; then
	git checkout --detach "${VDE_REF}"
	git apply "${TOPDIR}"/patches/vde-2/*.patch
fi

rm -rf build
mkdir build
cd build
cmake .. \
	-DCMAKE_INSTALL_PREFIX="${PREFIX}" \
	-DCMAKE_INSTALL_LIBDIR=lib \
	'-DCMAKE_INSTALL_RPATH=$ORIGIN/../lib' \
	-DWITH_VDEPLUG4=OFF \
	-DENABLE_CRYPTCAB=OFF \
	-DENABLE_VXLAN=OFF \
	-DENABLE_ROUTER=OFF \
	-DENABLE_PCAP=OFF \
	-DENABLE_VDE_OVER_NS=OFF
make -j"$(nproc)"
rm -rf "${PREFIX}"
make install
echo "vde: ${PREFIX}/bin"
