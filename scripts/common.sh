# Shared by the scripts: paths, the pmbootstrap call, the target's settings.
# Environment: TARGET (default zynthian), NURA_WORK (pmbootstrap work dir, default
# ~/nura-work), NURA_SRC (checkouts of the source repositories, default ~/nura-src),
# NURA_OUT (packages and images to keep, default ./out), NURA_ARCH (aarch64, default, or x86_64).
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
TARGET=${TARGET:-zynthian}
. "$here/targets/$TARGET.sh"

NURA_WORK=${NURA_WORK:-$HOME/nura-work}
NURA_SRC=${NURA_SRC:-$HOME/nura-src}
NURA_OUT=${NURA_OUT:-$here/out}
CFG=${NURA_CFG:-$HOME/.config/pmbootstrap-nura-$TARGET.cfg}
# pmbootstrap's pmaports checkout (its default path; CI caches it)
PMAPORTS=${NURA_PMAPORTS:-$HOME/.local/var/pmbootstrap/cache_git/pmaports}
ARCH=${NURA_ARCH:-aarch64}
# The devices of the architecture (DEVICES_<arch> in the target file; DEVICES: aarch64's)
eval "DEVICES=\${DEVICES_$ARCH:-\${DEVICES:-}}"
# Other settings of the architecture (<VAR>_<arch> in the target file, e.g. STAGES_armv7)
eval "STAGES=\${STAGES_$ARCH:-\$STAGES} UI=\${UI_$ARCH:-\$UI}"
eval "IMAGE_PACKAGES=\${IMAGE_PACKAGES_$ARCH:-\${IMAGE_PACKAGES:-}} ADD_ARCH=\${ADD_ARCH_$ARCH:-}"
# pmbootstrap's service manager (SERVICE_MANAGER[_<arch>] in the target file, default systemd)
eval "SERVICE_MANAGER=\${SERVICE_MANAGER_$ARCH:-\${SERVICE_MANAGER:-systemd}}"
eval "OVERLAY=\${OVERLAY_$ARCH:-\${OVERLAY:-}}"
# Target name in cache keys: as before for aarch64, <target>_<arch> for the others (no "-":
# prune-cache.sh splits keys at "-")
KEY_TARGET=$TARGET
[ "$ARCH" = aarch64 ] || KEY_TARGET=${TARGET}_$ARCH

pmb() {
	pmbootstrap -c "$CFG" -y "$@"
}

# @repo/path -> checkout path; other paths relative to nura-builds
resolve() {
	case $1 in
		@*) r=${1#@}; echo "$NURA_SRC/${r%%/*}${r#"${r%%/*}"}" ;;
		/*) echo "$1" ;;
		*) echo "$here/$1" ;;
	esac
}

# What a stage builds: STAGE_<stage>_<arch> if the target file has it, else STAGE_<stage>
stage_builds() {
	eval "printf '%s\n' \"\${STAGE_$1_$ARCH:-\${STAGE_$1:-}}\""
}

# The --src builds of all of the target's stages (STAGES) for the architecture: "checkout package"
# per package (--src=@<checkout>[/path] <package>...; options left out)
src_builds() {
	for s in $STAGES; do stage_builds "$s" | tr ';' '\n'; done |
		awk '{ c = ""; for (i = 1; i <= NF; i++) if ($i ~ /^--src=@/) { c = substr($i, 8); sub(/\/.*/, "", c) }
		       if (c != "") for (i = 1; i <= NF; i++) if ($i !~ /^-/) print c, $i }'
}

# A package's recipe directory in nura-builds (aports/, devices/, overlays/; nothing when it is
# elsewhere, e.g. in a checkout) and the hash of its files (scripts/src-skip.sh, collect-new.sh)
recipe_dir() {
	f=$(find "$here/aports" "$here/devices" "$here/overlays" -path "*/$1/APKBUILD" 2>/dev/null | head -n 1)
	[ -z "$f" ] || dirname "$f"
}
recipe_hash() {
	(cd "$1" && find . -type f | LC_ALL=C sort | xargs sha256sum) | sha256sum | cut -c1-16
}

# Hash of a stage's inputs, for the package cache key: what it builds (STAGE_<stage>, so adding a
# package to the list invalidates the cache) and its recipe directories (INPUTS_<stage>)
# The CPU baseline's hash when scripts/abuild-cpu.conf has flags for $ARCH (a "<arch>)" branch),
# nothing otherwise: a change rebuilds only that architecture's packages (plan-packages.py likewise)
cpu_baseline_hash() {
	! grep -q "^[[:space:]]*$ARCH)" "$here/scripts/abuild-cpu.conf" || sha256sum < "$here/scripts/abuild-cpu.conf"
}

stage_hash() {
	builds=$(stage_builds "$1")
	eval "inputs=\${INPUTS_$1:-}"
	# shellcheck disable=SC2154 # set by eval
	{
		echo "$builds"
		# the CPU baseline, for the architectures it has flags for (scripts/abuild-cpu.conf)
		cpu_baseline_hash
		# the service manager the packages are built for, when it isn't systemd
		[ "$SERVICE_MANAGER" = systemd ] || echo "service manager: $SERVICE_MANAGER"
		for p in $inputs; do
			d=$(resolve "$p")
			(cd "$d" && find . -type f ! -path "*/.git/*" | LC_ALL=C sort | xargs sha256sum)
		done
	} | sha256sum | cut -c1-16
}

# The local package repository (built .apk files) as a tarball, and back. The files belong to
# pmbootstrap's build user (uid 12345), so with sudo, keeping the owners.
packages_dir() {
	echo "$NURA_WORK/packages"
}
save_packages() {
	mkdir -p "$NURA_OUT"
	# a stage whose packages are all up to date in the binary repositories builds nothing:
	# pmbootstrap then has made no local repository
	sudo mkdir -p "$NURA_WORK/packages"
	sudo tar -C "$NURA_WORK" -cf "$NURA_OUT/packages.tar" packages
	sudo chown "$(id -u):$(id -g)" "$NURA_OUT/packages.tar"
}
restore_packages() {
	[ -f "$NURA_OUT/packages.tar" ] || return 0
	sudo tar -C "$NURA_WORK" --same-owner -xf "$NURA_OUT/packages.tar"
}

# A foreign architecture (armv7 on the aarch64 runner): the cross toolchain first, in a pmbootstrap
# run of its own. When postmarketOS' binary repository lags behind pmaports' recipe (2026-12-25:
# gcc-armv7 15.2.0-r9 published, the recipe 16.2.0 for Alpine's gcc 16.2.0), pmbootstrap builds
# gcc-armv7 in the middle of the first armv7 build, zaps the buildroots after it and then fails to
# set up crossdirect in the deleted armv7 buildroot ("ln -s /native/lib/ld-musl-aarch64.so.1 ...:
# No such file or directory", zynthian-testing run 51777500513). Built here (a no-op when the
# published one is current), the toolchain is in the local repository before any buildroot is set
# up. Not published: collect-new.sh takes only edge/$ARCH. Called by build.sh,
# build-set.sh and build-packages.sh before their first build (once per job: the marker).
cross_toolchain_first() {
	local native cross_done
	native=$(uname -m)
	cross_done="$NURA_WORK/.cross-toolchain-$ARCH"
	if [ "$ARCH" = armv7 ] && [ "$native" != armv7 ] && [ ! -e "$cross_done" ]; then
		echo "::group::pmbootstrap build --arch $native gcc-armv7 (the cross toolchain first)"
		if pmb build --arch "$native" gcc-armv7; then
			touch "$cross_done"
		else
			echo "::warning::the cross toolchain gcc-armv7 didn't build first; the stage's builds try it themselves"
		fi
		echo "::endgroup::"
	fi
}
