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

# The overlays' local sources against their sha512sums, in the checkout and in pmaports' copy
# (pmbootstrap builds from the copy): a mismatch shows before abuild's "FAILED"
if [ -s "$NURA_WORK/nura-overlays" ]; then
	while read -r dir; do
		for root in "$here/$OVERLAY" "$PMAPORTS"; do
			[ -f "$root/$dir/APKBUILD" ] || continue
			(cd "$root/$dir" && awk '/^sha512sums="/{f=1;next} f&&/^"/{f=0} f' APKBUILD |
				while read -r sum name; do
					[ -f "$name" ] || continue
					[ "$(sha512sum < "$name" | cut -d' ' -f1)" = "$sum" ] && continue
					echo "checksum mismatch: $root/$dir/$name ($(wc -c < "$name") bytes)"
					[ "$root" = "$PMAPORTS" ] && diff "$here/$OVERLAY/$dir/$name" "$name" | head -20
				done)
		done
	done < "$NURA_WORK/nura-overlays"
fi

status=0
eval "keepgoing=\${KEEPGOING_${stage}_$ARCH:-\${KEEPGOING_$stage:-}}"
failed=$(mktemp)
echo "$builds" | tr ';' '\n' | while read -r args; do
	[ -n "$args" ] || continue
	set --
	for a in $args; do
		case $a in
			--src=@*) set -- "$@" "--src=$(resolve "${a#--src=}")" ;;
			*) set -- "$@" "$a" ;;
		esac
	done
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
