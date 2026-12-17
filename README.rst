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
  create the bridge ``br-qemu`` with one tap interface per instance
  (needs root rights)

``setup-qboot.sh``
  clone and build the qboot firmware for ``IMAGE=debian`` in ``qboot/``

``kernel.config``, ``kernel-kcsan.config``
  kernel configuration fragments for ``setup-linux-next.sh``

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

It needs ``mmdebstrap``, ``e2fsprogs`` (1.47.1 or later) and
``qemu-img``. Settings like the Debian release or the SSH keys for root
are described at the top of the script.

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

Settings
--------

The settings at the top of ``run.sh`` can be overridden from the
environment:

``IMAGE``
  ``openwrt`` (default) or ``debian``

``KERNEL``
  kernel for the ``debian`` image (default:
  ``linux-next/arch/x86/boot/bzImage``)

``QBOOT``
  firmware for the ``debian`` image (default: ``qboot/build/bios.bin``)

``NUM_SESSIONS``
  number of instances (default: 3)

``NETWORK``
  ``tap`` (default, from ``setup-network.sh``) or ``mcast``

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
