#!/bin/sh
# AKMS build helper for snd_hda_macbookpro (runs inside the AKMS build sandbox).
#
# AKMS copies the source tree to $builddir and invokes build() from AKMBUILD.
# The sandbox has no network access, so the kernel sound/hda source tree is
# taken from, in order:
#   1. akms/kernel-src/linux-<kernel_version>-sound-hda.tar.xz in the source tree
#   2. /var/cache/snd_hda_macbookpro/linux-<kernel_version>.tar.xz (full kernel tarball)
#   3. the bundled akms/kernel-src/linux-7.3.9-sound-hda.tar.xz
set -eu

: "${BUILDDIR:?BUILDDIR is required}"
: "${KERNEL_VER:?KERNEL_VER is required}"
: "${KERNEL_SRCDIR:?KERNEL_SRCDIR is required}"

BUNDLED_KERNEL_VER=7.3.9

cd "$BUILDDIR"

# A setgid bit inherited from the source directory would make everything we
# create inherit a group that may be unmapped inside AKMS's user namespace
# (overflowgid), which breaks GNU patch's ownership preservation with EINVAL.
chmod -R g-s "$BUILDDIR" 2>/dev/null || true

# KERNEL_VER looks like 7.3.9-0-lts.
kernel_version=${KERNEL_VER%%-*}
major=${kernel_version%%.*}
rest=${kernel_version#*.}
minor=${rest%%.*}
case "$major:$minor" in
	*[!0-9:]*)
		echo "error: cannot parse kernel version from '$KERNEL_VER'" >&2
		exit 1
		;;
esac

if [ "$major" -lt 6 ] || { [ "$major" -eq 6 ] && [ "$minor" -lt 17 ]; }; then
	echo "error: this AKMS build supports Linux 6.17 and later (got $KERNEL_VER)" >&2
	exit 1
fi

archive=
full_tarball=0
if [ -f "akms/kernel-src/linux-$kernel_version-sound-hda.tar.xz" ]; then
	archive="akms/kernel-src/linux-$kernel_version-sound-hda.tar.xz"
elif [ -f "/var/cache/snd_hda_macbookpro/linux-$kernel_version.tar.xz" ]; then
	archive="/var/cache/snd_hda_macbookpro/linux-$kernel_version.tar.xz"
	full_tarball=1
elif [ -f "akms/kernel-src/linux-$BUNDLED_KERNEL_VER-sound-hda.tar.xz" ]; then
	archive="akms/kernel-src/linux-$BUNDLED_KERNEL_VER-sound-hda.tar.xz"
	if [ "$kernel_version" != "$BUNDLED_KERNEL_VER" ]; then
		echo "warning: no sound/hda source for $kernel_version found; falling back to bundled $BUNDLED_KERNEL_VER source" >&2
		echo "warning: stage /var/cache/snd_hda_macbookpro/linux-$kernel_version.tar.xz if the build fails" >&2
	fi
else
	echo "error: no kernel sound/hda source archive available for $KERNEL_VER" >&2
	exit 1
fi

echo "Preparing kernel sound/hda sources from $archive"
rm -rf build
mkdir -p build
# --no-same-owner avoids applying the archive's host uid/gid; combined with the
# cp step below this keeps every file owned by the sandbox build user/gid.
if [ "$full_tarball" -eq 1 ]; then
	unxz -c "$archive" | tar --no-same-owner --strip-components=2 -xf - --directory=build \
		"linux-$kernel_version/sound/hda"
else
	unxz -c "$archive" | tar --no-same-owner -xf - --directory=build
fi

if [ ! -d "$BUILDDIR/build/hda/codecs/cirrus" ]; then
	echo "error: extracted archive does not contain hda/codecs/cirrus" >&2
	exit 1
fi

# Re-create the tree with cp so every file is owned by the current build
# uid/gid, independent of ownership recorded in the archive.
mv "$BUILDDIR/build/hda" "$BUILDDIR/build/hda.extracted"
cp -R "$BUILDDIR/build/hda.extracted" "$BUILDDIR/build/hda"
rm -rf "$BUILDDIR/build/hda.extracted"
hda_dir="$BUILDDIR/build/hda"

# Same preparation as install.cirrus.driver.sh for kernels >= 6.17.
cd "$hda_dir"
patch -b -p1 < "$BUILDDIR/patch_cs8409.c.diff"
patch -b -p1 < "$BUILDDIR/patch_cs8409.h.diff"

mv Makefile Makefile.orig
mv common/Makefile common/Makefile.orig
mv codecs/Makefile codecs/Makefile.orig
mv codecs/cirrus/Makefile codecs/cirrus/Makefile.orig

cp "$BUILDDIR/makefiles/Makefile" "$hda_dir/Makefile"
cp "$BUILDDIR/makefiles/Makefile_common" "$hda_dir/common/Makefile"
cp "$BUILDDIR/makefiles/Makefile_codecs" "$hda_dir/codecs/Makefile"
cp "$BUILDDIR/makefiles/Makefile_cirrus" "$hda_dir/codecs/cirrus/Makefile"

cp "$BUILDDIR/patch_cirrus/cirrus_apple.h" "$hda_dir/codecs/cirrus/"
cp "$BUILDDIR/patch_cirrus/patch_cirrus_boot84.h" "$hda_dir/codecs/cirrus/"
cp "$BUILDDIR/patch_cirrus/patch_cirrus_new84.h" "$hda_dir/codecs/cirrus/"
cp "$BUILDDIR/patch_cirrus/patch_cirrus_real84.h" "$hda_dir/codecs/cirrus/"
cp "$BUILDDIR/patch_cirrus/patch_cirrus_hda_generic_copy.h" "$hda_dir/codecs/cirrus/"
cp "$BUILDDIR/patch_cirrus/patch_cirrus_real84_i2c.h" "$hda_dir/codecs/cirrus/"

cd "$BUILDDIR"
make ${MAKEFLAGS:-} KERNELRELEASE="$KERNEL_VER" KDIR="$KERNEL_SRCDIR"

module="build/hda/codecs/cirrus/snd-hda-codec-cs8409.ko"
if [ ! -f "$module" ]; then
	echo "error: build finished but $module was not produced" >&2
	exit 1
fi
echo "Built $module for $KERNEL_VER"
