#!/bin/sh
# Leave a checkout's --src builds out of the target's build when its published packages are from
# the same source: the checkout is at the commit they were built from, or its commits since then
# change only documentation (scripts/docs-only.sh). A --src build gets the version
# <pkgver>_p<build time>, so a rebuild would publish a new version of the same package; left out,
# the published package stays (fetch-released.sh put it into the local repository, the builds that
# depend on it take it from there) and the documentation commits ride along with the next real
# change. Only for the repositories scripts/docs-only.conf lists (uniwidgets; zynthian-ui's
# strand/port, the checkout zynthian-ui-tomita: the key owner/name@branch, REPOS' branch).
#
# The published commit: publish.sh records it per --src package in the release's manifest.json
# ("checkout", "commit", "recipe": the hash of its recipe directory). Left out only when every
# package the checkout's --src builds make (all stages) has such an entry with the same commit, its
# recipe is unchanged and the release has the entry's version. A rebuild without a source change
# (e.g. after a Python upgrade): bump pkgrel in the recipe, or NURA_SRC_SKIP=0 (zynthian.yml:
# rebuild-checkouts).
#
# A checkout left out is set back to the published commit (and so recorded in sources.txt: the
# packages and the manifests then name the commit they were built from). Writes
# $NURA_OUT/src-skip.txt (the checkouts left out, read by build.sh). After setup.sh and
# fetch-released.sh; needs gh (docs-only.sh: GitHub's compare).
#
# Usage: src-skip.sh         (NURA_SRC_SKIP=0: leave nothing out)
. "$(dirname "$0")/common.sh"

skip="$NURA_OUT/src-skip.txt"
: > "$skip"
released="$NURA_OUT/released"
if [ "${NURA_SRC_SKIP:-1}" = 0 ]; then
	echo "src-skip: off (NURA_SRC_SKIP=0): every --src build is built"
	exit 0
fi
if [ ! -f "$released/manifest.json" ] || [ ! -f "$released/APKINDEX.tar.gz" ]; then
	echo "src-skip: no published index (fetch-released.sh): every --src build is built"
	exit 0
fi
python3 "$here/scripts/apkindex.py" list "$released/APKINDEX.tar.gz" > "$released/list.txt"

builds=$(src_builds)
for c in $(echo "$builds" | awk '{print $1}' | sort -u); do
	url=$(echo "$REPOS" | awk -v n="$c" '$1 == n {print $2}')
	branch=$(echo "$REPOS" | awk -v n="$c" '$1 == n {print $3}')
	repo=$(echo "$url" | sed -n 's|^https://github.com/\([^/]*/[^/]*[^/.]\)\(\.git\)\{0,1\}/\{0,1\}$|\1|p')
	[ -n "$repo" ] || continue
	# docs-only.conf's key: owner/name@branch (only that branch's checkouts, e.g. zynthian-ui's
	# strand/port, not its main), else owner/name
	if "$here/scripts/docs-only.sh" --configured "$repo@$branch"; then
		repo=$repo@$branch
	elif ! "$here/scripts/docs-only.sh" --configured "$repo"; then
		continue
	fi
	head=$(git -C "$NURA_SRC/$c" rev-parse HEAD)
	pkgs=$(echo "$builds" | awk -v n="$c" '$1 == n {print $2}' | xargs)
	# the published commit of every package (one line "commit" or a reason)
	pub=$(for p in $pkgs; do
		d=$(recipe_dir "$p")
		h=$([ -z "$d" ] || recipe_hash "$d")
		v=$(awk -v n="$p" '$1 == n {print $2}' "$released/list.txt")
		python3 - "$released/manifest.json" "$p" "$c" "$h" "$v" <<-'PY'
		import json, sys
		path, pkg, checkout, recipe, version = sys.argv[1:]
		e = json.load(open(path)).get("packages", {}).get(pkg)
		if not e or "commit" not in e:
		    print(f"- {pkg}: no published commit in the manifest")
		elif e.get("checkout") != checkout:
		    print(f"- {pkg}: published from {e.get('checkout') or 'a recipe'}, not the checkout {checkout}")
		elif not recipe or e.get("recipe") != recipe:
		    print(f"- {pkg}: its recipe changed since {e.get('version')}")
		elif e.get("version") != version:
		    print(f"- {pkg}: published {version or 'nothing'}, the manifest's commit is {e.get('version')}'s")
		else:
		    print(e["commit"], pkg, version)
		PY
	done)
	if echo "$pub" | grep -q '^- '; then
		echo "src-skip: $c: built ($(echo "$pub" | sed -n 's/^- //p' | paste -sd ';' | sed 's/;/; /g'))"
		continue
	fi
	commit=$(echo "$pub" | awk '{print $1}' | sort -u)
	if [ "$(echo "$commit" | wc -l)" != 1 ]; then
		echo "src-skip: $c: built (its packages were published from different commits)"
		continue
	fi
	versions=$(echo "$pub" | awk '{print $2, $3}' | paste -sd ',' | sed 's/,/, /g')
	if [ "$commit" = "$head" ]; then
		why="at the published commit"
	elif "$here/scripts/docs-only.sh" "$repo" "$commit" "$head"; then
		why="only documentation since the published commit"
	else
		echo "src-skip: $c: built ($repo $(echo "$head" | cut -c1-12) has changes since the published $(echo "$commit" | cut -c1-12))"
		continue
	fi
	# back to the published commit: what the packages are built from
	git -C "$NURA_SRC/$c" fetch -q --depth 1 origin "$commit"
	git -C "$NURA_SRC/$c" checkout -q FETCH_HEAD
	awk -v n="$c" -v s="$commit" '$1 == n {$4 = s} {print}' "$NURA_OUT/sources.txt" > "$NURA_OUT/sources.txt.new"
	mv "$NURA_OUT/sources.txt.new" "$NURA_OUT/sources.txt"
	echo "$c" >> "$skip"
	msg="$c: $repo $(echo "$head" | cut -c1-12) is $why $(echo "$commit" | cut -c1-12): not rebuilt, the published packages stay ($versions); checkout set to $(echo "$commit" | cut -c1-12)"
	echo "src-skip: $msg"
	[ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "- $msg" >> "$GITHUB_STEP_SUMMARY"
done
