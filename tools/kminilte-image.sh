#!/bin/sh
# Samsung Galaxy S5 mini (samsung-kminilte, docs/samsung-kminilte.md): a Nura image with the downstream
# or the mainline kernel (KERNEL), built in the builder VM (tools/s3ve3g-builder.sh TARGET=kminilte, its own pmbootstrap work
# dir and config there): setup, the packages of overlays/kminilte, pmbootstrap install (console UI,
# OpenRC), export. Results: OUT/boot.img and OUT/samsung-kminilte-sparse.img (Android sparse) for
#   heimdall flash --BOOT boot.img --USERDATA samsung-kminilte-sparse.img
# Starts the builder VM when it isn't running and powers it off afterwards unless another run uses it
# (/tmp/vm-deploy-users in the VM, as tools/vm-deploy.sh).
#
# Environment: KERNEL (downstream, the default: linux-samsung-kminilte, 3.4; mainline:
# linux-postmarketos-exynos3470, the bring-up kernel; the device package's kernel subpackage),
# OUT (default ./out/kminilte/images, for mainline images-mainline), PASSWORD_FILE (the image user's password, default
# ./out/kminilte/user-password.txt, made once: a random one), SSH_KEYS (public keys put into the image,
# default ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub, those that exist), VM_DIR (the builder VM's
# directory, default /mnt/ssd860/qemu/nura-builds-builder), PORT (its SSH port, default 2240).
set -u
KERNEL=${KERNEL:-downstream}
case $KERNEL in
	downstream) kpkg=linux-samsung-kminilte ;;
	mainline) kpkg=linux-postmarketos-exynos3470 ;;
	*) echo "KERNEL: downstream or mainline" >&2; exit 1 ;;
esac
here=$(cd "$(dirname "$0")/.." && pwd)
PORT=${PORT:-2240}
VM_DIR=${VM_DIR:-/mnt/ssd860/qemu/nura-builds-builder}
OUT=${OUT:-$here/out/kminilte/images$([ "$KERNEL" = mainline ] && echo -mainline)}
PASSWORD_FILE=${PASSWORD_FILE:-$here/out/kminilte/user-password.txt}
SSH_KEYS=${SSH_KEYS:-$(ls ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub 2>/dev/null)}
v() { ssh -p "$PORT" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 user@127.0.0.1 "$@"; }
if [ ! -f "$PASSWORD_FILE" ]; then
	mkdir -p "$(dirname "$PASSWORD_FILE")"
	(umask 077; python3 -I -c 'import secrets; print(secrets.token_urlsafe(12))' > "$PASSWORD_FILE")
	echo "== new password for the image's user: $PASSWORD_FILE"
fi
started=0
if ! v true 2>/dev/null; then
	# zynthian-ui's tools/run_qemu.sh, as for tools/vm-deploy.sh
	(cd "$here/../zynthian-ui" && setsid nohup tools/run_qemu.sh -d "$VM_DIR" -s 32G -m 8G -c 16 -D none -A none -p "$PORT" -w 8100 </dev/null > "$VM_DIR/run.log" 2>&1 &)
	started=1
	for i in $(seq 100); do v true 2>/dev/null && break; sleep 3; done
	for i in $(seq 30); do v nslookup gitlab.postmarketos.org >/dev/null 2>&1 && break; sleep 2; done
fi
mark=/tmp/vm-deploy-users/$(hostname)-kminilte-$$
v "mkdir -p /tmp/vm-deploy-users && touch $mark"
finish() {
	v "rm -f $mark"
	if [ $started = 1 ]; then
		others=$(v "find /tmp/vm-deploy-users -type f -mmin -180 | wc -l" 2>/dev/null || echo 0)
		if [ "$others" = 0 ] && ! v "pgrep -f pmbootstrap >/dev/null"; then v "sudo poweroff" >/dev/null 2>&1; echo "== VM powered off"; else echo "== VM left on: $others other runs"; fi
	fi
}
trap finish EXIT
cfg=/home/user/.config/pmbootstrap-kminilte.cfg
cd "$here" || exit 1
echo "== setup"
TARGET=kminilte tools/s3ve3g-builder.sh setup || exit 1
# the user's SSH keys into the image
v "mkdir -p /home/user/kminilte-keys"
# shellcheck disable=SC2086 # a list
cat $SSH_KEYS | v "cat > /home/user/kminilte-keys/authorized.pub"
v "pmbootstrap -c $cfg config ssh_keys True && pmbootstrap -c $cfg config ssh_key_glob '/home/user/kminilte-keys/*.pub' && pmbootstrap -c $cfg config kernel $KERNEL"
echo "== build"
TARGET=kminilte tools/s3ve3g-builder.sh build $kpkg device-samsung-kminilte firmware-samsung-kminilte || exit 1
echo "== install"
# fresh chroots (zap without -p keeps the built packages): the rootfs chroot of an earlier run has its
# kernel installed, and a different KERNEL's package can't overwrite its /boot/vmlinuz
v "pmbootstrap -c $cfg -y zap" || exit 1
# The 3.4 kernel's ext4 doesn't know metadata_csum(_seed) and orphan_file ("unsupported optional features
# (2000)"). pmbootstrap leaves metadata_csum out only for devices in its downstream categories, and the
# overlay has the device in device/testing: drop them from the native chroot's mke2fs defaults, which
# pmbootstrap install's mkfs.ext4 uses (this work dir is the S5 mini's own)
v "pmbootstrap -c $cfg chroot -- apk add -q e2fsprogs" || exit 1
v "sudo sed -i -E '/^[[:space:]]*ext4 = \{/,/\}/ s/,(metadata_csum_seed|metadata_csum|orphan_file)//g' /home/user/pmb-work-kminilte/chroot_native/etc/mke2fs.conf && grep -A2 '^[[:space:]]*ext4 = {' /home/user/pmb-work-kminilte/chroot_native/etc/mke2fs.conf" || exit 1
pw=$(cat "$PASSWORD_FILE")
v "pmbootstrap -c $cfg install --no-fde --password '$pw'" || exit 1
# the mke2fs defaults still without those features (pmbootstrap didn't recreate the chroot)?
v "grep -A1 '^[[:space:]]*ext4 = {' /home/user/pmb-work-kminilte/chroot_native/etc/mke2fs.conf | grep -qE 'metadata_csum|orphan_file'" && { echo "mke2fs.conf was reset: the image has metadata_csum" >&2; exit 1; }
echo "== export"
v "rm -rf /tmp/kminilte-export && pmbootstrap -c $cfg export /tmp/kminilte-export >/dev/null && ls -lL /tmp/kminilte-export" || exit 1
# the rootfs image is sparse already (deviceinfo_flash_sparse: pmbootstrap install converts it)
mkdir -p "$OUT"
for f in /tmp/kminilte-export/boot.img /home/user/pmb-work-kminilte/chroot_native/home/pmos/rootfs/samsung-kminilte.img; do
	scp -q -P "$PORT" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "user@127.0.0.1:$f" "$OUT/" || exit 1
done
mv "$OUT/samsung-kminilte.img" "$OUT/samsung-kminilte-sparse.img"
ls -l "$OUT"
echo "== done"
