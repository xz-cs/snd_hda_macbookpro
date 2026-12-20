#!/bin/bash
# AKMS (Alpine Kernel Module Support) helper for snd_hda_macbookpro.
# Called from install.cirrus.driver.sh with --akms or --akms-remove.

set -e

cur_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)
# AKMBUILD is a POSIX shell fragment and defines modname and modver.
. "$cur_dir/AKMBUILD"

src_base='/usr/src'
src_dir="$src_base/${modname}-${modver}"

action='install'
while getopts :r arg; do
	case "$arg" in
		r) action='remove';;
		*) echo "Usage: $0 [-r]" >&2; exit 1;;
	esac
done

# Optional -k <kernel> passed through as AKMS_TARGET_KERNEL.
target_kernel=${AKMS_TARGET_KERNEL:-}
kopt=()
[[ -n $target_kernel ]] && kopt=(-k "$target_kernel")

if [[ $(id -u) -ne 0 ]]; then
	echo "akms.sh: must be run as root (use sudo)" >&2
	exit 1
fi

if ! command -v akms >/dev/null 2>&1; then
	echo "akms not found. On Alpine Linux install it with: sudo apk add akms" >&2
	exit 1
fi

if [[ $action == 'remove' ]]; then
	uninstall_k=(-k all)
	[[ -n $target_kernel ]] && uninstall_k=(-k "$target_kernel")
	if akms status "${kopt[@]}" "$modname" >/dev/null 2>&1; then
		akms uninstall "${uninstall_k[@]}" "$modname" || echo "warning: akms uninstall reported an error" >&2
	else
		echo "AKMS module $modname is not registered"
	fi
	if [[ -d $src_dir ]]; then
		rm -rf -- "$src_dir"
		echo "Removed $src_dir"
	fi
	depmod -a || true
	exit 0
fi

# AKMS's default install directory kernel/extra/akms/ does NOT override an
# in-tree module with the same name in depmod; only updates/ has priority.
# Configure AKMS to install under updates/akms/.
if [[ ! -f /etc/akms.conf ]]; then
	echo "/etc/akms.conf not found; is akms installed correctly?" >&2
	exit 1
fi
if ! grep -qE '^[[:space:]]*modules_dest_path=/updates/akms([[:space:]]|$)' /etc/akms.conf; then
	printf '\n# snd_hda_macbookpro: install under updates/ so depmod prefers it over the in-tree cs8409 module\nmodules_dest_path=/updates/akms\n' >> /etc/akms.conf
	echo "Configured modules_dest_path=/updates/akms in /etc/akms.conf"
fi

# Direct installs put the module in updates/, which takes precedence over
# AKMS's kernel/extra/akms/ in depmod. Remove those legacy copies so the
# AKMS-managed module is the one depmod selects.
shopt -s nullglob
legacy=(
	/lib/modules/*/updates/codecs/cirrus/snd-hda-codec-cs8409.ko*
	/lib/modules/*/updates/dkms/snd-hda-codec-cs8409.ko*
)
shopt -u nullglob
for f in "${legacy[@]}"; do
	rm -f -- "$f"
	echo "Removed legacy non-AKMS module $f"
done

# AKMS needs OverlayFS for its disposable build root.
if command -v modprobe >/dev/null 2>&1; then
	modprobe overlay 2>/dev/null || true
fi

# Keep a copy in /usr/src so the AKMS kernel hook finds and rebuilds it when a
# new kernel is installed.
rm -rf -- "$src_dir"
mkdir -p -- "$src_dir"
tar -C "$cur_dir" -cf - \
	--exclude='./.git' --exclude='./build' --exclude='./.gitignore' . | \
	tar -C "$src_dir" -xf -
chown -R root:root "$src_dir"
# Directories under /home can have a setgid bit (drwxr-sr-x). If preserved,
# files created under /var/lib/akms inherit group root, which is unmapped in
# AKMS's user namespace and makes GNU patch fail with EINVAL when preserving
# ownership. Clear setgid bits in the installed source tree.
chmod -R g-s "$src_dir"
chmod 755 "$src_dir"

echo "Installed AKMS source tree to $src_dir"
akms install -r "${kopt[@]}" "$src_dir"

echo "AKMS status:"
akms status "${kopt[@]}" "$modname" || true

kernel_for_modinfo=${target_kernel:-$(uname -r)}
if command -v modinfo >/dev/null 2>&1; then
	echo "Installed module for $kernel_for_modinfo:"
	modinfo -k "$kernel_for_modinfo" -n snd-hda-codec-cs8409 || true
fi
