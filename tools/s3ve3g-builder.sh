#!/bin/sh
# Build the Samsung Galaxy S III Neo's packages in a QEMU VM (zynthian-ui's tools/run_qemu.sh
# with the Nura amd64 image, set up with tools/qemu_setup.sh: key login, passwordless sudo),
# so that builds need no sudo on this machine: pmbootstrap runs in the VM, with its own work dir
# and the pmaports checkout at its default path, the overlays copied into it.
#
# Usage: tools/s3ve3g-builder.sh COMMAND [ARGS]
#   setup         once: pmbootstrap, a pmaports clone, the config (OpenRC, edge), pmbootstrap init
#   sync          this repository to the VM and the overlays into its pmaports (after changes)
#   build [PKG..] sync, then pmbootstrap build --force (default: the kernel and the device package)
#                 (--arch armv7 for packages that aren't the device's). For these builds only:
#                 CFLAGS_EXTRA="..." more C/C++ flags, as a CI stage's (the armv7 plugins:
#                 "-funsafe-math-optimizations -O3"); DBG=1 a -dbg subpackage for every package
#                 (the same code, symbols in /usr/lib/debug: install it and musl-dbg on the phone
#                 for perf record --call-graph dwarf). Local profiling only, not CI
#   fetch         the VM's repository of the target's architecture (armv7, aarch64) to OUT (for tools/s3ve3g-deploy.sh: REPO=OUT)
#   key           install the VM's package signing key on the phone (once: apk trusts the packages)
#   ssh [CMD]     a shell or command in the VM
# Environment: TARGET (default s3ve3g; kminilte: the Galaxy S5 mini, overlays/kminilte, with its own
# work dir and config in the VM, docs/samsung-kminilte.md; hermes: the Redmi Note 2, overlays/hermes, aarch64, docs/xiaomi-hermes.md), PORT (the VM's SSH port, default 2240), PMB_WORK (this machine's pmbootstrap work dir,
# whose downloaded sources build copies to the VM, default ~/.local/var/pmbootstrap-s3ve3g), OUT (default ./out/s3ve3g/packages),
# PHONE (default jeff@172.16.<the phone's USB /24>.1: 43 S III Neo, 44 S5 mini, 45 Redmi Note 2), KNOWN_HOSTS (the phone's ssh known_hosts file).
# The VM (agents: own directory and ports, headless, see zynthian-ui's docs/qemu-testing.md):
#   cd ~/bastel/github/zynthian-ui
#   tools/run_qemu.sh -d /mnt/ssd860/qemu/nura-builds-builder -s 32G -m 8G -c 16 -D none -A none \
#           -p 2240 -w 8100 < /dev/null > /mnt/ssd860/qemu/nura-builds-builder/run.log 2>&1 &
#   tools/qemu_setup.sh -p 2240
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
PORT=${PORT:-2240}
TARGET=${TARGET:-s3ve3g}
case $TARGET in
	s3ve3g) device=samsung-s3ve3g hostname=s3neo net=43 default_pkgs="linux-postmarketos-qcom-msm8226 device-samsung-s3ve3g" arch=armv7 ;;
	kminilte) device=samsung-kminilte hostname=s5mini net=44 default_pkgs="linux-samsung-kminilte device-samsung-kminilte" arch=armv7 ;;
	hermes) device=xiaomi-hermes hostname=redmi net=45 default_pkgs="linux-postmarketos-mediatek-mt6795 linux-xiaomi-hermes device-xiaomi-hermes" arch=aarch64 ;;
	*) echo "unknown TARGET $TARGET" >&2; exit 1 ;;
esac
OUT=${OUT:-$here/out/$TARGET/packages}
# each phone's own USB /24 (device packages: /etc/unudhcpd.conf): .43 S III Neo, .44 S5 mini
PHONE=${PHONE:-jeff@172.16.$net.1}
commit=6b904fc480
vm_opts="-p $PORT -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
vm() {
	# shellcheck disable=SC2086 # options
	ssh $vm_opts user@127.0.0.1 "$@"
}
# In the VM
# the S III Neo's as before; others their own (a work dir per device: pmbootstrap init, chroots)
if [ "$TARGET" = s3ve3g ]; then work=/home/user/pmb-work; else work=/home/user/pmb-work-$TARGET; fi
cfg=/home/user/.config/pmbootstrap-$TARGET.cfg
pmaports=$work/cache_git/pmaports

cmd=${1:-}
[ $# -gt 0 ] && shift
case $cmd in
setup)
	vm "sudo apk add -q pmbootstrap git openssl rsync"
	vm "mkdir -p /home/user/.config $work/cache_git
		[ -d $pmaports/.git ] || git clone -q --filter=blob:none https://gitlab.postmarketos.org/postmarketOS/pmaports.git $pmaports
		cat > $cfg <<CFG
[pmbootstrap]
aports = $pmaports
build_pkgs_on_install = False
device = $device
hostname = $hostname
is_default_channel = False
jobs = \$(nproc)
locale = C.UTF-8
service_manager = openrc
ssh_keys = False
timezone = Europe/Berlin
ui = console
user = user
work = $work

[providers]
postmarketos-base-ui-audio-backend = postmarketos-base-ui-audio-backend-pipewire

[mirrors]
CFG"
	"$0" sync
	vm "[ -f $work/version ] || { yes '' | timeout 900 pmbootstrap -c $cfg init >/dev/null 2>&1 || true; }
		[ -f $work/version ] && echo 'pmbootstrap: initialised' || { echo 'pmbootstrap init failed' >&2; exit 1; }
		pmbootstrap -c $cfg config aports"
	;;
sync)
	# shellcheck disable=SC2086
	rsync -a --delete --exclude .git --exclude out -e "ssh $vm_opts" "$here/" user@127.0.0.1:/home/user/nura-builds/
	vm "TARGET=$TARGET PMAPORTS=$pmaports WORKTREE=$pmaports /home/user/nura-builds/tools/s3ve3g-pmaports.sh $commit"
	# nura-builds' own recipes (aports/: plugins, engines) in pmaports, as scripts/setup.sh links them
	vm "ln -sfn /home/user/nura-builds/aports $pmaports/nura-builds"
	# the CPU baseline (armv7: NEON, VFPv4) into the build user's abuild.conf
	vm "[ ! -d $work/config_abuild ] || /home/user/nura-builds/scripts/abuild-cpu.sh $work >/dev/null"
	;;
build)
	# shellcheck disable=SC2086 # a list
	[ $# -gt 0 ] || set -- $default_pkgs
	"$0" sync
	# sources this machine has already downloaded (GitHub rate-limits the VM's tarball downloads)
	dist=${PMB_WORK:-$HOME/.local/var/pmbootstrap-s3ve3g}/cache_distfiles
	if [ -d "$dist" ]; then
		# shellcheck disable=SC2086
		rsync -a --ignore-existing --chown=12345:12345 --rsync-path="sudo rsync" -e "ssh $vm_opts" \
			"$dist/" "user@127.0.0.1:$work/cache_distfiles/"
	fi
	if [ -n "${CFLAGS_EXTRA:-}" ] || [ -n "${DBG:-}" ]; then
		# the build's extra flags and -dbg subpackages in the build user's abuild.conf; the
		# baseline alone again afterwards (also when the build fails)
		vm "DBG='${DBG:-}' /home/user/nura-builds/scripts/abuild-cpu.sh $work '${CFLAGS_EXTRA:-}'"
		set +e
		vm "pmbootstrap -c $cfg build --force $*"
		rc=$?
		vm "/home/user/nura-builds/scripts/abuild-cpu.sh $work >/dev/null"
		exit $rc
	fi
	vm "pmbootstrap -c $cfg build --force $*"
	;;
fetch)
	mkdir -p "$OUT"
	# shellcheck disable=SC2086
	rsync -a --delete -e "ssh $vm_opts" "user@127.0.0.1:$work/packages/edge/$arch/" "$OUT/$arch/"
	ls -l "$OUT/$arch" | grep -E 'samsung|msm8226|xiaomi|APKINDEX'
	;;
key)
	tmp=$(mktemp -d)
	trap 'rm -rf "$tmp"' EXIT
	vm "sudo sh -c 'cat $work/config_abuild/*.rsa.pub'" > "$tmp/key.pub"
	name=$(vm "sudo sh -c 'cd $work/config_abuild && ls *.rsa.pub'")
	[ -s "$tmp/key.pub" ] && [ -n "$name" ] || { echo "no signing key in the VM yet (build something first)" >&2; exit 1; }
	ssh_phone="ssh -o BatchMode=yes ${KNOWN_HOSTS:+-o UserKnownHostsFile=$KNOWN_HOSTS}"
	# shellcheck disable=SC2086
	$ssh_phone "$PHONE" "sudo tee /etc/apk/keys/$name >/dev/null" < "$tmp/key.pub"
	echo "phone trusts $name"
	;;
ssh)
	if [ $# -gt 0 ]; then vm "$@"; else
		# shellcheck disable=SC2086
		ssh -t $vm_opts user@127.0.0.1
	fi
	;;
*)
	sed -n '2,/^set -eu/{/^set -eu/d;s/^# \{0,1\}//;p}' "$0"
	exit 1
	;;
esac
