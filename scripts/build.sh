#!/bin/sh
# Build one stage of the target (targets/<target>.sh: STAGE_<name>), then save the local package
# repository to $NURA_OUT/packages.tar and remove the build chroots (disk space on CI runners).
# The packages are saved also when a build fails (exit status 1): CI caches them as a partial
# result, so the next attempt builds only what is still missing.
#
# Usage: build.sh STAGE      (scripts/setup.sh first)
#        build.sh --hash STAGE   print the hash of the stage's inputs (cache key)
. "$(dirname "$0")/common.sh"

if [ "${1:-}" = "--hash" ]; then
	stage_hash "$2"
	exit 0
fi
stage=$1
builds=$(stage_builds "$stage")
[ -n "$builds" ] || { echo "no stage $stage in targets/$TARGET.sh" >&2; exit 1; }

eval "seed=\${SEED_$stage:-}"
# shellcheck disable=SC2154
if [ -n "$seed" ]; then
	"$(resolve "$seed")" "$CFG"
fi

# The overlays' local sources against their sha512sums, by position as abuild compares them, in
# pmaports' copy (pmbootstrap builds from it): scripts/check-sums.py; a report, the build decides
if [ -s "$NURA_WORK/nura-overlays" ]; then
	# shellcheck disable=SC2046 # a list of directories
	python3 "$here/scripts/check-sums.py" $(sed "s|^|$PMAPORTS/|" "$NURA_WORK/nura-overlays") || true
fi

# A --src build refuses to build anything else ("Additional packages need building"): a dependency
# whose recipe in aports is newer than the published package (a set's recipe pushed, its sets run
# not published yet; 2026-12-23 zynthian-jalv for zynthian-ui-testing). Then the dependencies it
# lists are built first, normally (pmbootstrap build <dep>, with their own outdated dependencies),
# and the --src build is retried once. They are built only for this build, not published
# (collect-new.sh leaves out the files in $NURA_OUT/unpublished.txt): a set's package has one
# publisher, sets.yml with its manifest entry; a second build of the same version is another file
# under the same name (the index's checksum, clients with the older index would fail). The --src
# package goes out with the published dependency until the set publishes the new one (its
# dependencies are by name; an so: dependency on a new library version waits for the set). A
# dependency that is one of the target's own stage packages (built explicitly) is published as such.
unpub="$NURA_OUT/unpublished.txt"
mkdir -p "$NURA_OUT"
touch "$unpub"
own=$(for s in $STAGES; do stage_builds "$s" | tr ';' '\n'; done | tr ' ' '\n' | grep -v '^-' | grep . | sort -u)
out=$(mktemp)
marker=$(mktemp)
# pmbootstrap build ARGS..., its output also in $out
pmb_build() {
	rcf=$(mktemp)
	{ pmb build --arch "$ARCH" "$@" 2>&1; echo $? > "$rcf"; } | tee "$out"
	rc=$(cat "$rcf"); rm -f "$rcf"
	return "$rc"
}
# after a failed --src build ARGS...: build the dependencies it asked for, then retry it once
src_deps_retry() {
	grep -q "Additional packages need building" "$out" || return 1
	names=$(printf '%s\n' "$@" | grep -v '^-' || true)
	deps=$(sed 's/\x1b\[[0-9;]*m//g' "$out" | sed -n 's|^.*   \* [^/ ]*/\([^ /]*\)$|\1|p' |
		grep -vxF "$names" | sort -u || true)
	[ -n "$deps" ] || return 1
	echo "::warning::$stage: --src build of $names needs $(echo "$deps" | tr '\n' ' ')built first (newer recipe than the published package): building it for this build, not publishing it"
	for d in $deps; do
		touch "$marker"
		echo "::group::pmbootstrap build $d (dependency of the --src build $names)"
		pmb_build "$d" || { echo "::endgroup::"; return 1; }
		echo "::endgroup::"
		if echo "$own" | grep -qxF "$d"; then
			echo "$d: one of the target's stage packages, published"
		else
			sudo find "$(packages_dir)/edge/$ARCH" -name '*.apk' -newer "$marker" -exec basename {} \; |
				tee -a "$unpub" | sed 's/^/not published: /'
		fi
	done
	echo "retrying: pmbootstrap build $*"
	pmb_build "$@"
}

# A foreign architecture (armv7 on the aarch64 runner): the cross toolchain first, in a pmbootstrap
# run of its own. When postmarketOS' binary repository lags behind pmaports' recipe (2026-12-25:
# gcc-armv7 15.2.0-r9 published, the recipe 16.2.0 for Alpine's gcc 16.2.0), pmbootstrap builds
# gcc-armv7 in the middle of the first armv7 build, zaps the buildroots after it and then fails to
# set up crossdirect in the deleted armv7 buildroot ("ln -s /native/lib/ld-musl-aarch64.so.1 ...:
# No such file or directory", zynthian-testing run 51777500513). Built here (a no-op when the
# published one is current), the toolchain is in the local repository before any buildroot is set
# up. Not published: collect-new.sh takes only edge/$ARCH.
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

status=0
eval "keepgoing=\${KEEPGOING_${stage}_$ARCH:-\${KEEPGOING_$stage:-}}"
failed=$(mktemp)
# the checkouts whose --src builds scripts/src-skip.sh left out (their published packages stay)
srcskip=$(cat "$NURA_OUT/src-skip.txt" 2>/dev/null || true)
echo "$builds" | tr ';' '\n' | while read -r args; do
	[ -n "$args" ] || continue
	set --
	left=
	for a in $args; do
		case $a in
			--src=@*)
				c=${a#--src=@}
				! echo "$srcskip" | grep -qxF "${c%%/*}" || left=${c%%/*}
				set -- "$@" "--src=$(resolve "${a#--src=}")" ;;
			*) set -- "$@" "$a" ;;
		esac
	done
	if [ -n "$left" ]; then
		echo "pmbootstrap build $args: left out (scripts/src-skip.sh: the published packages of $left are from the same source)"
		continue
	fi
	echo "::group::pmbootstrap build $*"
	if ! pmb_build "$@" && ! { case " $* " in *" --src="*) src_deps_retry "$@" ;; *) false ;; esac; }; then
		echo "::endgroup::"
		# KEEPGOING_<stage>[_<arch>] (target file): go on with the next build, list the failures
		[ -n "$keepgoing" ] || exit 1
		echo "::warning::$stage: pmbootstrap build $* failed on $ARCH"
		echo "$*" >> "$failed"
		continue
	fi
	echo "::endgroup::"
done || status=1
if [ -s "$failed" ]; then
	echo "$stage: failed on $ARCH (KEEPGOING):"; sed 's/^/  /' "$failed"
	[ -n "${GITHUB_STEP_SUMMARY:-}" ] && { echo "### $stage: failed on $ARCH"; sed 's/^/- /' "$failed"; } >> "$GITHUB_STEP_SUMMARY"
fi
rm -f "$failed" "$out" "$marker"

save_packages
# The build chroots and the HTTP cache, not the packages or distfiles
pmb zap -hc || true
exit $status
