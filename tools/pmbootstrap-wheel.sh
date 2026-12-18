#!/bin/sh
# Build pmbootstrap's wheel for VERSION from postmarketOS' GitLab and upload it to this repository's
# release "pmbootstrap", the fallback of scripts/setup.sh when GitLab is down. Prints the two lines
# for setup.sh (PMB_VERSION, PMB_WHEEL_SHA256): put them there when moving to VERSION.
#
#   tools/pmbootstrap-wheel.sh 3.12.1
#
# Needs git, pip (python3 -m pip), gh (logged in, push access). The 3.12.1 wheel came from uv's cache
# while GitLab was down (2026-12-18), with all files checked against its RECORD.
set -eu
version=${1:?usage: $0 VERSION}
repo=hjanetzek/nura-builds
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
python3 -m pip wheel --no-deps -w "$dir" \
	"git+https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git@$version"
wheel="$dir/pmbootstrap-$version-py3-none-any.whl"
[ -f "$wheel" ] || { echo "no $wheel (got: $(ls "$dir"))" >&2; exit 1; }
gh release view pmbootstrap -R "$repo" >/dev/null 2>&1 ||
	gh release create pmbootstrap -R "$repo" --latest=false --title "pmbootstrap (CI fallback)" \
		--notes "pmbootstrap wheels: scripts/setup.sh's fallback when GitLab is down"
gh release upload pmbootstrap -R "$repo" --clobber "$wheel"
echo "PMB_VERSION=$version"
echo "PMB_WHEEL_SHA256=$(sha256sum "$wheel" | cut -d' ' -f1)"
