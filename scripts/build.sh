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
	if ! pmb build --arch "$ARCH" "$@"; then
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
rm -f "$failed"

save_packages
# The build chroots and the HTTP cache, not the packages or distfiles
pmb zap -hc || true
exit $status
