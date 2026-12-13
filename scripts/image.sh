#!/bin/sh
# Build the image of the target for a device from the packages in the local repository (restored
# by setup.sh), and write it to $NURA_OUT/<target>-<device>.img.zst (with IMAGE_QCOW2_<device>
# also <target>-<device>.qcow2, compressed).
# With IMAGE_KITS_<device, "-" as "_"> in the target file (e.g. IMAGE_KITS_zynthian_rpi4="V4 V5"):
# instead one image per zynthian kit, $NURA_OUT/<target>-<device>-<kit>.img.zst, the kit preset in
# zynthian.txt on the boot partition (zynthian-hw's zynthian-kit-boot sets it up at the first
# boot); written with mtools into the image file, without mounting it.
#
# Usage: image.sh DEVICE
# Environment: NURA_PASSWORD (the user's password in the image; default IMAGE_PASSWORD of the
# target file, else "147147": change it on the device with passwd).
. "$(dirname "$0")/common.sh"

device=$1
pmb config device "$device"
pmb config ui "$UI"
# The kernel of devices that offer a choice (device-<codename>-kernel-<name> subpackages):
# IMAGE_KERNEL_<device, "-" as "_"> in the target file (e.g. rpi or rpi-rt for zynthian-rpi4);
# pmbootstrap's default "stable" otherwise
eval "kernel=\${IMAGE_KERNEL_$(echo "$device" | tr - _):-stable}"
# shellcheck disable=SC2154 # set by eval
pmb config kernel "$kernel"
# IMAGE_PACKAGES (target file, e.g. IMAGE_PACKAGES_armv7) and the device's EXTRA_PACKAGES_<device,
# "-" as "_"> (e.g. zynthian-hw for zynthian-rpi4): packages installed besides the UI's
eval "extra=\${EXTRA_PACKAGES_$(echo "$device" | tr - _):-}"
# shellcheck disable=SC2154 # set by eval
# nura-builds-repo in every image: nura-builds' package repository as an apk source (updates)
add=$(echo nura-builds-repo $IMAGE_PACKAGES $extra | tr ' ' ',')
pmb install --password "${NURA_PASSWORD:-${IMAGE_PASSWORD:-147147}}" ${add:+--add "$add"}

img="$NURA_WORK/chroot_native/home/pmos/rootfs/$device.img"
[ -f "$img" ] || { echo "no image at $img" >&2; exit 1; }
mkdir -p "$NURA_OUT"
# The packages in the image (its rootfs' apk database, which pmbootstrap leaves in
# chroot_rootfs_<device>): "name version arch" per line, $NURA_OUT/<target>-<device>.packages.txt,
# for the release manifest (scripts/release-manifest.py images, docs/release-manifest.md); one
# list for all kits of a device (the same rootfs)
installed="$NURA_WORK/chroot_rootfs_$device/usr/lib/apk/db/installed"
sudo test -f "$installed" || installed="$NURA_WORK/chroot_rootfs_$device/lib/apk/db/installed"
if sudo test -f "$installed"; then
	sudo cat "$installed" | awk '/^P:/ { p = substr($0, 3) } /^V:/ { v = substr($0, 3) } /^A:/ { a = substr($0, 3) }
		/^$/ { if (p != "") print p, v, a; p = "" } END { if (p != "") print p, v, a }' |
		sort > "$NURA_OUT/$TARGET-$device.packages.txt"
	echo "$(wc -l < "$NURA_OUT/$TARGET-$device.packages.txt") packages in the image"
else
	echo "image.sh: no apk database in the rootfs ($installed), no package list" >&2
fi
eval "kits=\${IMAGE_KITS_$(echo "$device" | tr - _):-}"
# shellcheck disable=SC2154 # set by eval
if [ -z "$kits" ]; then
	sudo zstd -T0 -10 -q -f "$img" -o "$NURA_OUT/$TARGET-$device.img.zst"
	sudo chown "$(id -u):$(id -g)" "$NURA_OUT/$TARGET-$device.img.zst"
	# Android boot image (devices flashed with heimdall or fastboot: kernel, initramfs, device
	# tree), next to the image as <target>-<device>-boot.img.zst
	bootimg="$NURA_WORK/chroot_rootfs_$device/boot/boot.img"
	if sudo test -f "$bootimg"; then
		sudo zstd -q -f "$bootimg" -o "$NURA_OUT/$TARGET-$device-boot.img.zst"
		sudo chown "$(id -u):$(id -g)" "$NURA_OUT/$TARGET-$device-boot.img.zst"
	fi
	# A compressed qcow2 beside it (IMAGE_QCOW2_<device, "-" as "_">=SIZE in the target file, the
	# QEMU VM): QEMU boots it in place (zynthian-ui's tools/run_qemu.sh), no unpacking. Its virtual
	# size SIZE (costs nothing in the file; postmarketOS grows the root partition to the disk at
	# boot), as run_qemu.sh's fresh copies of the .img. zstd-compressed clusters (QEMU 5.1 or
	# newer). Left out above GitHub's 2 GiB per release file.
	eval "qcow2=\${IMAGE_QCOW2_$(echo "$device" | tr - _):-}"
	# shellcheck disable=SC2154 # set by eval
	# Not fatal: the .img.zst is the image, the qcow2 a convenience
	if [ -n "$qcow2" ] && ! command -v qemu-img >/dev/null; then
		echo "image.sh: no qcow2, IMAGE_QCOW2 needs qemu-img (qemu-utils)" >&2
	elif [ -n "$qcow2" ]; then
		q=$NURA_OUT/$TARGET-$device.qcow2
		if ! { sudo qemu-img convert -c -O qcow2 -o compression_type=zstd "$img" "$q" &&
			sudo chown "$(id -u):$(id -g)" "$q" && qemu-img resize -q "$q" "$qcow2"; }; then
			echo "image.sh: no qcow2 (qemu-img failed)" >&2
			sudo rm -f "$q"
		elif [ "$(stat -c %s "$q")" -ge $((2 * 1024 * 1024 * 1024)) ]; then
			echo "image.sh: $q is 2 GiB or more (GitHub's limit for a release file), left out" >&2
			rm -f "$q"
		fi
	fi
	ls -la "$NURA_OUT/$TARGET-$device"*.img.zst "$NURA_OUT/$TARGET-$device"*.qcow2 2>/dev/null || true
	exit 0
fi
# The boot partition (the first one, FAT) in the image, for mtools ("image@@offset")
command -v mcopy >/dev/null || { echo "image.sh: IMAGE_KITS needs mtools (mcopy)" >&2; exit 1; }
start=$(sudo sfdisk -J "$img" | python3 -c 'import json,sys; print(json.load(sys.stdin)["partitiontable"]["partitions"][0]["start"])')
for kit in $kits; do
	out=$NURA_OUT/$TARGET-$device-$kit.img
	sudo cp "$img" "$out"
	sudo chown "$(id -u):$(id -g)" "$out"
	mcopy -n -i "$out@@$((start * 512))" ::zynthian.txt "$NURA_OUT/zynthian.txt" 2>/dev/null ||
		printf '# zynthian on a Raspberry Pi: your zynthian kit\n' > "$NURA_OUT/zynthian.txt"
	{
		grep -v '^[[:space:]]*kit[[:space:]]*=' "$NURA_OUT/zynthian.txt"
		echo "# This image is for the zynthian $kit kit (another kit: change the line below)"
		echo "kit=$kit"
	} > "$NURA_OUT/zynthian-$kit.txt"
	mcopy -o -i "$out@@$((start * 512))" "$NURA_OUT/zynthian-$kit.txt" ::zynthian.txt
	echo "$out: kit=$kit in zynthian.txt"
	zstd -T0 -10 -q -f --rm "$out" -o "$out.zst"
	rm -f "$NURA_OUT/zynthian.txt" "$NURA_OUT/zynthian-$kit.txt"
	ls -la "$out.zst"
done
