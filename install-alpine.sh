#!/bin/sh
# Alpine Linux helper for snd_hda_macbookpro.
#
# Default: install the build dependencies and build/install the module directly
#          for the running kernel (one-shot, no automatic kernel-upgrade rebuild).
# --akms:  install AKMS (Alpine Kernel Module Support) and register the driver
#          with it, so it is rebuilt automatically when the kernel is updated.
set -e

if [ "$(id -u)" -ne 0 ]; then
	echo "Please run as root: sudo $0" >&2
	exit 1
fi

if [ ! -f /etc/alpine-release ]; then
	echo "This helper is for Alpine Linux only; use install.cirrus.driver.sh on other distros." >&2
	exit 1
fi

cd "$(dirname "$0")"

if [ "${1:-}" = "--akms" ] || [ "${1:-}" = "-a" ]; then
	shift
	echo "Installing AKMS and build prerequisites (bash, akms)..."
	apk add --no-cache bash akms
	command -v modprobe >/dev/null 2>&1 && modprobe overlay 2>/dev/null || true
	exec /bin/bash ./install.cirrus.driver.sh --akms "$@"
fi

# Alpine's linux-headers package only has userspace headers.  The kernel module
# build tree for the running kernel is in linux-lts-dev (linux-lts6.18-dev etc.
# on other kernel flavours).
lts_ver=$(sed -n '/^P:linux-lts$/,/^$/p' /lib/apk/db/installed 2>/dev/null | sed -n 's/^V://p' | head -n 1)

if [ -z "$lts_ver" ]; then
	echo "linux-lts is not installed; install the kernel development package matching 'uname -r'." >&2
	exit 1
fi

echo "Installing Alpine build dependencies (bash, linux-lts-dev=$lts_ver)..."
apk add --no-cache bash "linux-lts-dev=$lts_ver"

# install.cirrus.driver.sh needs bash, so exec it explicitly after installing bash.
exec /bin/bash ./install.cirrus.driver.sh "$@"
