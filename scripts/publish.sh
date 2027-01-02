#!/bin/sh
# Publish packages and images as GitHub releases of this repository (gh, GH_TOKEN with
# contents: write), docs/ci-plan.md:
#
# - the package repository: release "<arch>" (NURA_ARCH: aarch64, default, x86_64, armv7). apk
#   asks for <repository>/<arch>/APKINDEX.tar.gz, and release files are at
#   .../releases/download/<tag>/<file>, so with the architecture as the tag the repository is
#   https://github.com/<owner>/<repo>/releases/download, the same for all architectures.
#   Merged, not replaced: the published index (fetched now, not at the build's start) keeps every
#   package this publication doesn't bring; a package it brings replaces the published one of the
#   same name. Several workflows publish to the same release, so callers serialize this per
#   architecture (concurrency group publish-<arch>). Order: the new packages, then the index, then
#   the manifest, then the files the index no longer has (the published index never points to a
#   missing file). The index is signed with the CI key (NURA_ABUILD_KEY, NURA_ABUILD_KEY_NAME).
# - manifest.json in the same release: per package the recipe hash, version and set (or target)
#   it was built for (plan-packages.py: what has to be rebuilt), and when and by which run; a
#   target's --src package: the checkout and commit it was built from and its recipe's hash
#   (scripts/src-skip.sh: what needn't be rebuilt).
# - images: release "<target>-latest" (NURA_IMAGE_TAG), the images (.img.zst, .qcow2) replaced by
#   each build, each one without a moment without it (uploaded under a temporary name, renamed).
#
# Usage: publish.sh TARGET NEW_DIR... [-- IMAGE...]
#   NEW_DIR: collect-new.sh's directories (*.apk, APKINDEX.tar.gz of those, plan.json)
set -eu

here=$(cd "$(dirname "$0")/.." && pwd)
target=$1
shift
dirs=
while [ $# -gt 0 ] && [ "$1" != "--" ]; do
	dirs="$dirs $1"
	shift
done
[ "${1:-}" != "--" ] || shift
arch=${NURA_ARCH:-aarch64}
# NURA_CHANNEL: edge (default) publishes to "<arch>", a stable channel (v26.12) to "<channel>/<arch>"
# (its own apk repository .../releases/download/<channel>, docs/ci-plan.md "Channels")
channel=${NURA_CHANNEL:-edge}
default_tag=$arch
[ "$channel" = edge ] || default_tag=$channel/$arch
# NURA_RELEASE_TAG: another release (tests)
repo_tag=${NURA_RELEASE_TAG:-$default_tag}
image_tag=${NURA_IMAGE_TAG:-$target-latest}
run_url="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"
repository_url="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/releases/download"
# a release tag PREFIX/<arch> (e.g. mdt-testing/aarch64) is its own apk repository: .../download/PREFIX
case $repo_tag in */"$arch") repository_url="$repository_url/${repo_tag%/"$arch"}" ;; esac
apkindex="python3 $here/scripts/apkindex.py"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if [ "$channel" = edge ]; then
	notes="Package repository of nura-builds ($arch, Nura edge), signed with keys/nura-builds-ci.rsa.pub.

On a device (as root):"
	title="Package repository ($arch)"
else
	notes="Package repository of nura-builds ($arch, Nura $channel: the stable channel), signed with keys/nura-builds-ci.rsa.pub.

On a device running postmarketOS $channel, as root, after postmarketOS' and Alpine's repositories of the
release (docs/ci-plan.md \"Channels: edge and v26.12\"):"
	title="Package repository ($channel, $arch)"
fi
notes="$notes

    wget -O /etc/apk/keys/nura-builds-ci.rsa.pub https://raw.githubusercontent.com/${GITHUB_REPOSITORY:-}/main/keys/nura-builds-ci.rsa.pub
    echo $repository_url >> /etc/apk/repositories
    apk update && apk upgrade

manifest.json: how each package was built (recipe hash, set or target, run).

Updated by $run_url"

# The new packages of all directories, with one index of them
mkdir -p "$tmp/new"
newindex=
plans=
srcs=
for d in $dirs; do
	[ -f "$d/plan.json" ] && plans="$plans $d/plan.json"
	[ -f "$d/src-builds.txt" ] && srcs="$srcs $d/src-builds.txt"
	[ -f "$d/APKINDEX.tar.gz" ] || continue
	cp "$d"/*.apk "$tmp/new/"
	if [ -z "$newindex" ]; then
		newindex=$tmp/new.tar.gz
		cp "$d/APKINDEX.tar.gz" "$newindex"
	else
		$apkindex merge "$tmp/new2.tar.gz" "$newindex" "$d/APKINDEX.tar.gz" >/dev/null
		mv "$tmp/new2.tar.gz" "$newindex"
	fi
done
count=$(find "$tmp/new" -name '*.apk' | wc -l)
echo "publishing $count new or changed packages to release $repo_tag"

# Packages the distribution has now (sets/dropped.sh): out of the index, the manifest and the release
dropped=$(NURA_ARCH=$arch "$here/scripts/dropped.sh")

if [ "$count" -gt 0 ] || [ -n "$plans" ] || [ -n "$dropped" ]; then
	gh release view "$repo_tag" >/dev/null 2>&1 ||
		gh release create "$repo_tag" --prerelease --title "$title" --notes "$notes"
	# The published state, now (another workflow may have published since this build started)
	base=-
	if gh release download "$repo_tag" -D "$tmp/pub" -p APKINDEX.tar.gz 2>/dev/null; then
		base=$tmp/pub/APKINDEX.tar.gz
	fi
	gh release download "$repo_tag" -D "$tmp/pub" -p manifest.json 2>/dev/null ||
		echo '{"packages": {}}' > "$tmp/manifest.json.pub"
	[ -f "$tmp/pub/manifest.json" ] && mv "$tmp/pub/manifest.json" "$tmp/manifest.json.pub"

	release_id=$(gh api "repos/{owner}/{repo}/releases/tags/$repo_tag" --jq .id)
	assets=$(gh api "repos/{owner}/{repo}/releases/$release_id/assets?per_page=100" --paginate \
		--jq '.[] | "\(.name) \(.digest // "")"')
	# packages published but no index downloaded (a failed download, or the moment an upload
	# replaces it): a new index would list only this run's packages, and the old files would be
	# deleted below (arch-builds' x86_64 lost its database that way, 2027-01-02)
	if [ "$base" = - ] && echo "$assets" | grep -q '\.apk '; then
		echo "publish: $repo_tag has packages but no APKINDEX.tar.gz was downloaded: nothing published" >&2
		exit 1
	fi

	# Anything of the dropped origins still published?
	drop_now=
	if [ -n "$dropped" ] && [ "$base" != - ]; then
		drop_now=$($apkindex origins "$base" | while read -r origin _; do
			case " $dropped " in *" $origin "*) echo "$origin" ;; esac
		done | sort -u | tr '\n' ' ')
		[ -z "$drop_now" ] || echo "dropping (sets/dropped.sh): $drop_now"
	fi

	if [ "$count" -gt 0 ] || [ -n "$drop_now" ]; then
		# only dropping: no new index ("-")
		[ -n "$newindex" ] || newindex=-
		# Signing key for the index
		key=$tmp/key.rsa
		( umask 077; printf '%s\n' "${NURA_ABUILD_KEY:?NURA_ABUILD_KEY is not set}" > "$key" )
		$apkindex merge "$tmp/APKINDEX.tar.gz" "$base" "$newindex" --drop-origins "$dropped" \
			--key "$key" --key-name "${NURA_ABUILD_KEY_NAME:?}" --description "nura-builds $(if [ "$channel" = edge ]; then echo "$arch"; else echo "$channel $arch"; fi)"
		rm -f "$key"
		# an index that lost entries (not a publication's few replaced versions or a dropped origin):
		# stop before anything is uploaded or deleted; MAX_UNINDEXED raises the limit on purpose (a
		# large origin dropped with sets/dropped.sh)
		$apkindex list "$tmp/APKINDEX.tar.gz" | cut -d' ' -f3 > "$tmp/check-indexed.txt"
		unindexed=$(echo "$assets" | while read -r name _; do
			case $name in *.apk) echo "$name" ;; esac
		done | { grep -vxFf "$tmp/check-indexed.txt" || true; } | wc -l)
		if [ "$unindexed" -gt "${MAX_UNINDEXED:-40}" ]; then
			echo "publish: the new index leaves $unindexed published packages out (limit ${MAX_UNINDEXED:-40}): a broken index? nothing published" >&2
			exit 1
		fi

		# Upload what the release doesn't have as the same file (a rebuild with the same version is
		# another file under the same name: the index has its checksum, so the old one must go)
		new=
		for f in "$tmp/new"/*.apk; do
			[ -f "$f" ] || continue
			sum="sha256:$(sha256sum "$f" | cut -d' ' -f1)"
			echo "$assets" | grep -qxF "$(basename "$f") $sum" || new="$new $f"
		done
		# shellcheck disable=SC2086 # a list of files
		[ -z "$new" ] || { echo "uploading$(echo $new | wc -w | sed 's/^/ /') packages"; gh release upload "$repo_tag" $new --clobber; }
		gh release upload "$repo_tag" "$tmp/APKINDEX.tar.gz" --clobber
	fi

	# The manifest: the built packages' entries (those now in the index), the adopted ones
	HERE=$here DROPPED="$dropped" SRC_BUILDS="$srcs" python3 - "$tmp/manifest.json.pub" "$tmp/manifest.json" "$run_url" "$target" "${newindex:--}" $plans <<'PY'
import datetime, json, os, sys
sys.path.insert(0, os.path.join(os.environ.get("HERE", "."), "scripts"))
pub, out, run, target, newindex, plans = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], sys.argv[6:]
m = json.load(open(pub))
pk = m.setdefault("packages", {})
built = set()
versions = {}
if newindex != "-":
    import apkindex
    for b in apkindex.read_index(newindex)[1]:
        built.add(apkindex.field(b, "o") or apkindex.field(b, "P"))
        versions[apkindex.field(b, "P")] = apkindex.field(b, "V")
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%MZ")
n = a = 0
for p in plans:
    plan = json.load(open(p))
    for pkg, e in plan.get("hashes", {}).items():
        if pkg in built:
            pk[pkg] = dict(e, run=run, date=now, by=target)
            n += 1
    for pkg, e in plan.get("adopt", {}).items():
        if pkg not in pk:
            pk[pkg] = dict(e, run=None, date=now, by="adopted")
            a += 1
# the --src packages built now: the checkout and commit they are from, their recipe's hash
# (collect-new.sh's src-builds.txt; scripts/src-skip.sh leaves a checkout at that commit out)
for f in os.environ.get("SRC_BUILDS", "").split():
    for line in open(f):
        w = line.split()
        if len(w) == 4 and w[0] in built and w[0] in versions:
            pk[w[0]] = {"version": versions[w[0]], "checkout": w[1], "commit": w[2], "recipe": w[3],
                        "run": run, "date": now, "by": target}
            n += 1
for pkg in os.environ.get("DROPPED", "").split():
    pk.pop(pkg, None)
json.dump(m, open(out, "w"), indent=1, sort_keys=True)
print(f"manifest: {n} built, {a} adopted, {len(pk)} entries")
PY
	gh release upload "$repo_tag" "$tmp/manifest.json" --clobber

	# Files the index no longer has (replaced versions, dropped origins)
	if [ "$count" -gt 0 ] || [ -n "$drop_now" ]; then
		$apkindex list "$tmp/APKINDEX.tar.gz" | cut -d' ' -f3 > "$tmp/indexed.txt"
		echo "$assets" | while read -r name _; do
			case $name in *.apk) ;; *) continue ;; esac
			grep -qxF "$name" "$tmp/indexed.txt" || { echo "deleting $name"; gh release delete-asset "$repo_tag" "$name" -y; }
		done
	fi
	gh release edit "$repo_tag" --notes "$notes"
fi

# Images
[ $# -gt 0 ] || exit 0
image_notes="$target images built by nura-builds ($run_url). Write to a USB stick or SD card:
zstd -d < <file>.img.zst | sudo dd of=/dev/sdX bs=4M status=progress
Packages for updates: release \"$repo_tag\" (see its notes)."
# A guide for the image release (NURA_IMAGE_NOTES: a markdown file, e.g. docs/zynthian-rpi-testing.md
# for the Pi images), followed by the build's line
if [ -n "${NURA_IMAGE_NOTES:-}" ] && [ -f "$here/$NURA_IMAGE_NOTES" ]; then
	image_notes="$(cat "$here/$NURA_IMAGE_NOTES")

---
Built by $run_url"
fi
created=0
if ! gh release view "$image_tag" >/dev/null 2>&1; then
	# (a stable channel's images: its own release, e.g. zynthian-v26.12-latest, the channel in the title)
	if [ "$channel" = edge ]; then ititle="$target (latest build)"; else ititle="$target $channel (latest build)"; fi
	gh release create "$image_tag" --title "$ititle" --notes "$image_notes"
	created=1
fi
# Each image replaced without a gap: uploaded under a temporary name (gh's --clobber deletes the old
# file first, and the release would have none during the upload, minutes for 1 GB), then the old
# file deleted and the new one renamed (API, a second). Temporary files of an interrupted
# publication (cancelled run) deleted first, when older than 3 hours (not those of another
# architecture's publication uploading now: the Pi's and the QEMU image share the release).
# Never the release itself.
image_release_id=$(gh api "repos/{owner}/{repo}/releases/tags/$image_tag" --jq .id)
image_assets() {
	gh api "repos/{owner}/{repo}/releases/$image_release_id/assets?per_page=100" --paginate \
		--jq '.[] | "\(.id) \(.name)"'
}
gh api "repos/{owner}/{repo}/releases/$image_release_id/assets?per_page=100" --paginate \
	--jq '.[] | select((.name | startswith("uploading-")) and (now - (.created_at | fromdate)) > 10800) | "\(.id) \(.name)"' |
	while read -r id name; do
		echo "deleting the leftover $name"
		gh api -X DELETE "repos/{owner}/{repo}/releases/assets/$id"
	done
mkdir -p "$tmp/up"
for f in "$@"; do
	name=$(basename "$f")
	tmpname=uploading-${GITHUB_RUN_ID:-local}-$name
	ln "$f" "$tmp/up/$tmpname" 2>/dev/null || cp "$f" "$tmp/up/$tmpname"
	gh release upload "$image_tag" "$tmp/up/$tmpname"
	rm -f "$tmp/up/$tmpname"
	img_assets=$(image_assets)
	new_id=$(echo "$img_assets" | awk -v n="$tmpname" '$2 == n {print $1}')
	[ -n "$new_id" ] || { echo "publish.sh: $tmpname not in release $image_tag after the upload" >&2; exit 1; }
	echo "$img_assets" | awk -v n="$name" '$2 == n {print $1}' | while read -r old_id; do
		gh api -X DELETE "repos/{owner}/{repo}/releases/assets/$old_id"
	done
	gh api -X PATCH "repos/{owner}/{repo}/releases/assets/$new_id" -f name="$name" --jq '"\(.name): \(.size) bytes"'
done
# The notes: new ones with each publication, unless NURA_IMAGE_KEEP_NOTES (an architecture whose images
# share the release with another one's, e.g. the QEMU image (x86_64) beside the Pi's (aarch64), whose
# guide for testers stays); a new release has them already
[ "$created" = 1 ] || [ -n "${NURA_IMAGE_KEEP_NOTES:-}" ] || gh release edit "$image_tag" --notes "$image_notes"
