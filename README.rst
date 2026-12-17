.. SPDX-License-Identifier: MIT

=============================
Emulation environment scripts
=============================

Scripts to run multiple QEMU instances which are connected through a
virtual network. They are used to test batman-adv and other mesh
protocols with unmodified Linux kernels.

The setup is described in detail in the devtools documentation:
https://www.open-mesh.org/doc/devtools/Emulation_Environment.html

Files
=====

``run.sh``
  start the instances, interactive (inside screen) or in batch mode

``setup-debian-image.sh``
  create ``debian.qcow2`` for ``IMAGE=debian`` (no root rights needed).
  An existing image is kept unless ``FORCE=1`` is set

``setup-linux-next.sh``
  clone, configure and build the kernel for ``IMAGE=debian`` in
  ``linux-next/``

``setup-network.sh``
  create the virtual network: bridge ``br-qemu`` with one tap interface
  per instance (needs root rights) or vde switches with wirefilter links
  (``NETWORK=vde``)

``setup-vde.sh``
  clone, patch and build vde-2 in ``vde/`` for ``NETWORK=vde``

``setup-qboot.sh``
  clone and build the qboot firmware for ``IMAGE=debian`` in ``qboot/``

``kernel.config``, ``kernel-kcsan.config``
  kernel configuration fragments for ``setup-linux-next.sh``

``patches/vde-2/``
  patches for vde-2: coloured ports and larger frames

``examples/test-init-debian.sh``
  example for ``test-init.sh`` with the Debian image. ``test-init.sh`` is
  started in each instance during boot

This directory is the shared path. It is mounted as ``/host`` in the
instances. The image (``openwrt-x86-64-combined-ext4.img`` or
``debian.qcow2``), ``qboot/`` and the kernel (``linux-next/``) are
expected here too. ``.gitignore`` therefore ignores everything except
the files of this repository.

Usage
=====

The Debian image can be created with:

.. code-block:: sh

  ./setup-debian-image.sh

It needs ``mmdebstrap``, ``uidmap``, ``e2fsprogs`` (1.47.1 or later) and
``qemu-img``. Settings like the Debian release or the SSH keys for root
are described at the top of the script.

The user also needs a range of subordinate UIDs and GIDs in
``/etc/subuid`` and ``/etc/subgid``. Older accounts may not have one. It
can be added once as root, with a range which no other entry in these
files uses:

.. code-block:: sh

  usermod --add-subuids 100000-165535 --add-subgids 100000-165535 <user>

The script prints this command with a free range when the entry is
missing.

The kernel for the Debian image is created with:

.. code-block:: sh

  ./setup-linux-next.sh

It clones linux-next when ``linux-next/`` does not exist yet, configures
it with ``kernel.config`` and builds it. An existing tree is not
updated. Additional fragments can be given as arguments, e.g.
``./setup-linux-next.sh kernel-kcsan.config`` to replace KASAN with
KCSAN. ``REFERENCE=<local kernel repository>`` or ``DEPTH=1`` reduce the
download for the clone.

The firmware for the Debian image is created with:

.. code-block:: sh

  ./setup-qboot.sh

``run.sh`` stops with a hint to these scripts when the image, the kernel
or the firmware is missing.

Create ``test-init.sh``, e.g. from the example:

.. code-block:: sh

  cp examples/test-init-debian.sh test-init.sh

Interactive
-----------

.. code-block:: sh

  screen
  ./setup-network.sh
  ./run.sh

Each instance gets its own screen window with the serial console. The
QEMU monitor is reached with ``Ctrl-a c``. It is also available on
``machines/monitor<N>.sock``.

Batch
-----

.. code-block:: sh

  NETWORK=mcast BATCH=1 ./run.sh

The instances run the test from ``test-init.sh`` and power off.
``run.sh`` prints the result of each instance and exits with 0 only when
all of them passed. The console logs are stored in
``machines/console<N>.log``. ``NETWORK=mcast`` needs neither root
rights nor ``setup-network.sh``.

Topologies with vde
-------------------

The tap and mcast networks connect all instances to a single broadcast
domain. With ``NETWORK=vde``, each instance gets its own vde switch and
only the links from ``VDE_LINKS`` exist. Each link can have its own
loss, delay or bandwidth limit. No root rights are needed:

.. code-block:: sh

  ./setup-vde.sh
  NETWORK=vde VDE_LINKS="1 2; 2 3 -l 30" ./setup-network.sh
  NETWORK=vde BATCH=1 ./run.sh

The switches use coloured ports from ``patches/vde-2/``: packets are
forwarded from the instance to its links and from the links to the
instance, but not from one link to another one. The vde switches of
the distributions don't support this.

Settings
--------

The settings at the top of ``run.sh`` can be overridden from the
environment:

``IMAGE``
  ``openwrt`` (default) or ``debian``

``BASE_IMG``
  disk image of the instances (default:
  ``openwrt-x86-64-combined-ext4.img`` or ``debian.qcow2``)

``BASE_IMG_FMT``
  format of ``BASE_IMG`` (default: detected with ``qemu-img info``)

``KERNEL``
  kernel for the ``debian`` image (default:
  ``linux-next/arch/x86/boot/bzImage``)

``QBOOT``
  firmware for the ``debian`` image (default: ``qboot/build/bios.bin``)

``NUM_SESSIONS``
  number of instances (default: 3)

``NETWORK``
  ``tap`` (default, from ``setup-network.sh``), ``vde`` (from
  ``setup-network.sh``) or ``mcast``

``VDE_LINKS``
  links between the instances for ``NETWORK=vde``, e.g.
  ``"1 2; 2 3; 1 3 -l 60"``. Each link can have wirefilter options like
  loss (``-l``), delay (``-d``) or bandwidth (``-b``). Default: chain
  ``1-2-3-...``

``BATCH``
  ``1`` to enable the batch mode

``TIMEOUT``
  timeout in seconds for the batch mode (default: 300)

``SPLAT_REGEX``
  console log patterns which fail a batch run

Local defaults can be stored in ``run.conf``, which is not tracked. It
is read by ``run.sh`` and ``setup-network.sh``. The environment still
has priority when the defaults are set like this:

.. code-block:: sh

  : "${IMAGE:=debian}"
  : "${NUM_SESSIONS:=2}"

License
=======

The scripts and documentation are licensed under the MIT license. The
patches in ``patches/vde-2/`` are licensed under the GPL-2.0 like vde-2
itself.
