#!/bin/sh
# Xiaomi Redmi Note 2 (xiaomi-hermes, docs/xiaomi-hermes.md): a Nura image with the downstream kernel
# (linux-xiaomi-hermes, 3.10), built in the builder VM (tools/s3ve3g-builder.sh TARGET=hermes, its own
# pmbootstrap work dir and config there): setup, the packages of overlays/hermes, pmbootstrap install
# (console UI, OpenRC), export. Adapted from tools/kminilte-image.sh. Results: OUT/boot.img and
# OUT/xiaomi-hermes-sparse.img (Android sparse), split into OUT/userdata-raw.NN.img for this LK
# (tools/sparse-raw-split.py: it knows no FILL chunks, "Unknown chunk type"), for
#   fastboot flash boot boot.img
#   for f in userdata-raw.*.img; do fastboot flash userdata "$f"; done
# Never flash other partitions (preloader, lk, tee, nvram, proinfo, ...), and switch off LK's
# power-off charging first (fastboot oem off-mode-charge 0): see docs/xiaomi-hermes.md.
# Starts the builder VM when it isn't running and powers it off afterwards unless another run uses it
# (/tmp/vm-deploy-users in the VM, as tools/vm-deploy.sh).
#
# Environment: OUT (default ./out/hermes/images), PASSWORD_FILE (the image user's password, default
# ./out/hermes/user-password.txt, made once: a random one), SSH_KEYS (public keys put into the image,
# default ~/.ssh/id_ed25519.pub ~/.ssh/id_rsa.pub, those that exist), PMB_WORK (this machine's
# pmbootstrap work dir whose distfiles the builder copies to the VM, default ./out/hermes/pmb-dist),
# VM_DIR (the builder VM's directory, default /mnt/ssd860/qemu/nura-builds-builder), PORT (its SSH
# port, default 2240).
set -u
kpkg=linux-xiaomi-hermes
here=$(cd "$(dirname "$0")/.." && pwd)
PORT=${PORT:-2240}
VM_DIR=${VM_DIR:-/mnt/ssd860/qemu/nura-builds-builder}
OUT=${OUT:-$here/out/hermes/images}
export PMB_WORK=${PMB_WORK:-$here/out/hermes/pmb-dist}
PASSWORD_FILE=${PASSWORD_FILE:-$here/out/hermes/user-password.txt}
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
	# webconf on 8100, or 8110 when another VM has 8100 (run_qemu.sh refuses taken ports)
	w=8100; ss -tln 2>/dev/null | grep -q ":8100 " && w=8110
	(cd "$here/../zynthian-ui" && setsid nohup tools/run_qemu.sh -d "$VM_DIR" -s 32G -m 8G -c 16 -D none -A none -n -p "$PORT" -w "$w" -S 8392 </dev/null > "$VM_DIR/run.log" 2>&1 &)
	started=1
	for i in $(seq 100); do v true 2>/dev/null && break; sleep 3; done
	for i in $(seq 30); do v nslookup gitlab.postmarketos.org >/dev/null 2>&1 && break; sleep 2; done
fi
mark=/tmp/vm-deploy-users/$(hostname)-hermes-$$
v "mkdir -p /tmp/vm-deploy-users && touch $mark"
finish() {
	v "rm -f $mark"
	if [ $started = 1 ]; then
		others=$(v "find /tmp/vm-deploy-users -type f -mmin -180 | wc -l" 2>/dev/null || echo 0)
		if [ "$others" = 0 ] && ! v "pgrep -f pmbootstrap >/dev/null"; then v "sudo poweroff" >/dev/null 2>&1; echo "== VM powered off"; else echo "== VM left on: $others other runs"; fi
	fi
}
trap finish EXIT
cfg=/home/user/.config/pmbootstrap-hermes.cfg
cd "$here" || exit 1
echo "== setup"
TARGET=hermes tools/s3ve3g-builder.sh setup || exit 1
# the user's SSH keys into the image
v "mkdir -p /home/user/hermes-keys"
# shellcheck disable=SC2086 # a list
cat $SSH_KEYS | v "cat > /home/user/hermes-keys/authorized.pub"
v "pmbootstrap -c $cfg config ssh_keys True && pmbootstrap -c $cfg config ssh_key_glob '/home/user/hermes-keys/*.pub'"
echo "== build"
TARGET=hermes tools/s3ve3g-builder.sh build $kpkg device-xiaomi-hermes || exit 1
echo "== install"
# fresh chroots (zap without -p keeps the built packages)
v "pmbootstrap -c $cfg -y zap" || exit 1
# The 3.10 kernel's ext4 (as the S5 mini's 3.4) doesn't know metadata_csum(_seed) and orphan_file ("unsupported optional features
# (2000)"). pmbootstrap leaves metadata_csum out only for devices in its downstream categories, and the
# overlay has the device in device/testing: drop them from the native chroot's mke2fs defaults, which
# pmbootstrap install's mkfs.ext4 uses (this work dir is the Redmi Note 2's own)
v "pmbootstrap -c $cfg chroot -- apk add -q e2fsprogs" || exit 1
v "sudo sed -i -E '/^[[:space:]]*ext4 = \{/,/\}/ s/,(metadata_csum_seed|metadata_csum|orphan_file)//g' /home/user/pmb-work-hermes/chroot_native/etc/mke2fs.conf && grep -A2 '^[[:space:]]*ext4 = {' /home/user/pmb-work-hermes/chroot_native/etc/mke2fs.conf" || exit 1
pw=$(cat "$PASSWORD_FILE")
v "pmbootstrap -c $cfg install --no-fde --password '$pw'" || exit 1
# the mke2fs defaults still without those features (pmbootstrap didn't recreate the chroot)?
v "grep -A1 '^[[:space:]]*ext4 = {' /home/user/pmb-work-hermes/chroot_native/etc/mke2fs.conf | grep -qE 'metadata_csum|orphan_file'" && { echo "mke2fs.conf was reset: the image has metadata_csum" >&2; exit 1; }
echo "== export"
v "rm -rf /tmp/hermes-export && pmbootstrap -c $cfg export /tmp/hermes-export >/dev/null && ls -lL /tmp/hermes-export" || exit 1
# the rootfs image is sparse already (deviceinfo_flash_sparse: pmbootstrap install converts it)
mkdir -p "$OUT"
for f in /tmp/hermes-export/boot.img /home/user/pmb-work-hermes/chroot_native/home/pmos/rootfs/xiaomi-hermes.img; do
	scp -q -P "$PORT" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "user@127.0.0.1:$f" "$OUT/" || exit 1
done
mv "$OUT/xiaomi-hermes.img" "$OUT/xiaomi-hermes-sparse.img"
# LK puts ~420 characters of its own in front of the boot image's command line and crashes (a watchdog
# reset, before the kernel; TWRP then fails too: LK reads boot's header on every start) when the total
# overflows its buffer: pmbootstrap's ~170 characters (quiet, console, pmos_*_uuid, rootfsopts) do, the
# stock 73 don't. A short one; the initramfs finds pmOS_boot/pmOS_root by their labels.
python3 - "$OUT/boot.img" <<'PYEOF' || exit 1
import sys
p = sys.argv[1]; d = bytearray(open(p, 'rb').read())
assert d[:8] == b'ANDROID!'
cmd = b'bootopt=64S3,32N2,64N2 loglevel=8'
print('boot.img command line:', bytes(d[64:576]).split(b'\0')[0].decode(), '->', cmd.decode())
d[64:576] = cmd + b'\0' * (512 - len(cmd)); d[576:608] = b'\0' * 32
open(p, 'wb').write(d)
PYEOF
# pieces with RAW and DONT_CARE chunks only, each below LK's 128 MB download limit
rm -f "$OUT"/userdata-raw.*.img
python3 "$here/tools/sparse-raw-split.py" "$OUT/xiaomi-hermes-sparse.img" "$OUT/userdata-raw" 120 || exit 1
ls -l "$OUT"
echo "== done"
