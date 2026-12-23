#!/bin/sh
# After a build: the packages it added or changed (compared with fetch-released.sh's list), with
# an index of only those, to publish (publish.sh) or to hand to the next job, in
# $NURA_OUT/new/<name>/: *.apk, APKINDEX.tar.gz (unsigned), plan.json (the plan, for the manifest),
# sources.txt (the checkouts' commits, for the release manifest), src-builds.txt (the --src
# packages: "package checkout commit recipe-hash", for the manifest: scripts/src-skip.sh).
#
# Usage: collect-new.sh NAME [PLAN_JSON]
. "$(dirname "$0")/common.sh"

name=$1
dest="$NURA_OUT/new/$name"
rm -rf "$dest"
mkdir -p "$dest"
dir="$(packages_dir)/edge/$ARCH"
fetched="$NURA_OUT/released/fetched.txt"
[ -f "$fetched" ] || : > "$fetched"
n=0
for f in "$dir"/*.apk; do
	[ -f "$f" ] || continue
	sum=$(sudo sha256sum "$f" | cut -d' ' -f1)
	grep -qx "$sum  $(basename "$f")" "$fetched" && continue
	# dependencies a --src build needed built first, not this target's to publish (build.sh)
	if grep -qxF "$(basename "$f")" "$NURA_OUT/unpublished.txt" 2>/dev/null; then
		echo "left out (a dependency built for a --src build, build.sh): $(basename "$f")"
		continue
	fi
	sudo cp "$f" "$dest/"
	n=$((n + 1))
done
sudo chown -R "$(id -u):$(id -g)" "$dest"
[ -z "${2:-}" ] || cp "$2" "$dest/plan.json"
# the source checkouts' commits (setup.sh), for the release manifest
[ ! -f "$NURA_OUT/sources.txt" ] || cp "$NURA_OUT/sources.txt" "$dest/sources.txt"
# the --src packages with their checkout's commit and recipe hash (publish.sh records them in the
# manifest for the packages it publishes; src-skip.sh compares the next build's checkouts with them)
if [ -f "$NURA_OUT/sources.txt" ]; then
	src_builds | while read -r c p; do
		commit=$(awk -v n="$c" '$1 == n {print $4}' "$NURA_OUT/sources.txt")
		d=$(recipe_dir "$p")
		[ -z "$commit" ] || [ -z "$d" ] || echo "$p $c $commit $(recipe_hash "$d")"
	done > "$dest/src-builds.txt"
fi
if [ "$n" -gt 0 ]; then
	python3 "$here/scripts/apkindex.py" filter "$dir/APKINDEX.tar.gz" "$dest/APKINDEX.tar.gz" "$dest"/*.apk
fi
echo "$name: $n new or changed packages in $dest"
