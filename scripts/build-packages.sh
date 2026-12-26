#!/bin/sh
# Build packages by name (forced: also when the repository already has their version), with their
# missing or outdated dependencies. For trying single recipes (.github/workflows/packages.yml).
#
# Usage: build-packages.sh PKGNAME[=@REPO]...      (scripts/setup.sh first)
# PKGNAME=@REPO builds the package from the checkout of a source repository (pmbootstrap --src, as
# the stages do), e.g. zyncoder=@zyncoder. In the order given: a --src build doesn't build its
# missing dependencies (zyncoder-testing before zynthian-ui-testing).
. "$(dirname "$0")/common.sh"

[ $# -gt 0 ] || { echo "usage: $0 PKGNAME..." >&2; exit 1; }
for pkg in "$@"; do
	case $pkg in
		*=@*) case ${pkg%%=@*}${pkg#*=@} in *[!a-z0-9._+-]*) echo "not a package name: $pkg" >&2; exit 1 ;; esac ;;
		*[!a-z0-9._+-]*) echo "not a package name: $pkg" >&2; exit 1 ;;
	esac
done
# The seeds of the target's stages that build one of the packages (SEED_<stage>, as build.sh runs
# them): zynthian-testing's writes the testing recipes (zynthian-ui-testing, zyncoder-testing,
# zyncoder-hw-testing), zynthian's the distfiles of zynthian-ui's --src build. Each seed once.
seeded=
for s in $STAGES; do
	eval "seed=\${SEED_$s:-}"
	# shellcheck disable=SC2154 # set by eval
	[ -n "$seed" ] || continue
	case " $seeded " in *" $seed "*) continue ;; esac
	own=" $(stage_builds "$s" | tr ';' ' ' | tr -s ' ') "
	for pkg in "$@"; do
		case $own in
			*" ${pkg%%=@*} "*)
				echo "::group::seed of stage $s: $seed"
				"$(resolve "$seed")" "$CFG"
				echo "::endgroup::"
				seeded="$seeded $seed"
				break ;;
		esac
	done
done
cross_toolchain_first
for pkg in "$@"; do
	echo "::group::pmbootstrap build --force $pkg"
	case $pkg in
		*=@*) pmb build --arch "$ARCH" --force --src="$(resolve "@${pkg#*=@}")" "${pkg%%=@*}" ;;
		*) pmb build --arch "$ARCH" --force "$pkg" ;;
	esac
	echo "::endgroup::"
done
