#!/bin/sh
# Set up pmbootstrap for a target: check out the source repositories, write the pmbootstrap
# config, initialise the work dir (non-interactively), link the recipe directories into pmaports,
# install the package signing key and restore built packages from $NURA_OUT/packages.tar.
#
# Signing key (required in CI): NURA_ABUILD_KEY (the private key, PEM) and NURA_ABUILD_KEY_NAME (its
# file name, e.g. pmos@local-6ae1d406.rsa). Without them pmbootstrap creates a key per work dir:
# packages from different runs then don't trust each other, and the package cache is useless.
. "$(dirname "$0")/common.sh"

# pmbootstrap (the version the local builds use): from postmarketOS' GitLab; when that fails (it was
# down for hours on 2026-12-18: every build failed here), the same version's wheel from this
# repository's release "pmbootstrap", checked against its SHA-256 (tools/pmbootstrap-wheel.sh makes
# and uploads it for a new version and prints these lines)
PMB_VERSION=3.12.1
PMB_WHEEL_SHA256=b1aa249ac2f2d88c78e5c0584e50708af0566e56d26e77819d218f78f4509c56
if ! command -v pmbootstrap >/dev/null; then
	if ! pip install --user --break-system-packages \
		"git+https://gitlab.postmarketos.org/postmarketOS/pmbootstrap.git@$PMB_VERSION"; then
		echo "setup.sh: pmbootstrap from GitLab failed, using the wheel from the release pmbootstrap" >&2
		wheel_dir=$(mktemp -d)
		wheel="$wheel_dir/pmbootstrap-$PMB_VERSION-py3-none-any.whl"
		curl -fsSL --retry 3 -o "$wheel" \
			"https://github.com/hjanetzek/nura-builds/releases/download/pmbootstrap/${wheel##*/}"
		echo "$PMB_WHEEL_SHA256  $wheel" | sha256sum -c -
		pip install --user --break-system-packages "$wheel"
		rm -rf "$wheel_dir"
	fi
	export PATH="$HOME/.local/bin:$PATH"
fi
# CI: pmbootstrap 3.12.1's APKINDEX parser rejects a key that appears twice in a block, but apk
# splits a very long provides list over several p: lines: Alpine edge's armv7 community index has
# ocaml-compiler-libs with two (2026-12-23: "Key provides specified twice in block", zynthian-testing
# run 51278131568 on armv7). The list keys (provides, depends) are joined instead, as apk reads
# them; idempotent. Only in CI: a local pmbootstrap is the user's own install.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
	pmb_py=$(head -n 1 "$(command -v pmbootstrap)" | sed 's/^#!//')
	"$pmb_py" - <<'EOP'
import pmb.core.apk_package as m
path = m.__file__
s = open(path).read()
old = """            if key in ret:
                raise RuntimeError(f"Key {key} specified twice in block: {ret}")
"""
new = """            if key in ret and key in ("provides", "depends"):
                ret[key] += " " + line[2:]  # nura-builds: a list split over several lines
                continue
            if key in ret:
                raise RuntimeError(f"Key {key} specified twice in block: {ret}")
"""
if new in s:
    print("pmbootstrap: APKINDEX list keys over several lines: already patched")
elif old in s:
    open(path, "w").write(s.replace(old, new))
    print("pmbootstrap: APKINDEX list keys over several lines: patched", path)
else:
    print("pmbootstrap: APKINDEX parser changed, not patched (check whether still needed)")
EOP
fi

# Source repositories; what was checked out in $NURA_OUT/sources.txt ("name url ref commit", for the
# release manifest: collect-new.sh puts it into the build's artifact, docs/release-manifest.md)
mkdir -p "$NURA_SRC" "$NURA_OUT"
: > "$NURA_OUT/sources.txt"
# scripts/src-skip.sh decides anew after fetch-released.sh (an earlier run's list would leave out
# builds of these checkouts)
rm -f "$NURA_OUT/src-skip.txt"
echo "$REPOS" | while read -r name url branch recipes; do
	[ -n "$name" ] || continue
	var=$(echo "$name" | tr 'a-z-' 'A-Z_')_REF
	eval "ref=\${$var:-$branch}"
	# an abbreviated commit (7 to 39 hex digits, no branch or tag of that name; e.g. packages.yml
	# dispatched with zynthian-ui-ref=686cc2deb): the full SHA from GitHub's API (gh), fetched
	# exactly below; git can't fetch an abbreviated commit from a remote
	# shellcheck disable=SC2154 # set by eval
	if echo "$ref" | grep -qxE '[0-9a-f]{7,39}' && ! git ls-remote --exit-code -q "$url" "$ref" >/dev/null 2>&1; then
		full=$(gh api "repos/${url#https://github.com/}/commits/$ref" --jq .sha) ||
			{ echo "setup.sh: $name: no commit $ref in $url" >&2; exit 1; }
		echo "$name: $ref is commit $full"
		ref=$full
	fi
	if [ -d "$NURA_SRC/$name/.git" ]; then
		# undo the arch additions of an earlier run (below), or the checkout could refuse
		for p in $ADD_ARCH; do
			case $p in "@$name/"*) git -C "$NURA_SRC/$name" checkout -q -- "${p#"@$name/"}/APKBUILD" 2>/dev/null || true ;; esac
		done
		git -C "$NURA_SRC/$name" fetch -q origin "$ref"
		git -C "$NURA_SRC/$name" checkout -q FETCH_HEAD
	elif echo "$ref" | grep -qxE '[0-9a-f]{40}'; then
		# an exact commit (e.g. zynthian-ui-testing dispatched with a SHA: the branch may have been
		# force-pushed since): git clone --branch takes only branches and tags
		git init -q "$NURA_SRC/$name"
		git -C "$NURA_SRC/$name" remote add origin "$url"
		git -C "$NURA_SRC/$name" fetch -q --depth 1 origin "$ref"
		git -C "$NURA_SRC/$name" checkout -q FETCH_HEAD
	else
		git clone -q --depth 1 --branch "$ref" "$url" "$NURA_SRC/$name"
	fi
	echo "$name: $(git -C "$NURA_SRC/$name" log -1 --format='%h %s')"
	echo "$name $url $ref $(git -C "$NURA_SRC/$name" rev-parse HEAD)" >> "$NURA_OUT/sources.txt"
done

# Recipes of other repositories that don't list the architecture yet (ADD_ARCH_<arch> in the
# target file): add it to their arch= in the checkout
for p in $ADD_ARCH; do
	f=$(resolve "$p")/APKBUILD
	[ -f "$f" ] || { echo "ADD_ARCH: no $f" >&2; exit 1; }
	if ! grep -Eq "^arch=\"(.* )?($ARCH|all)( .*)?\"" "$f"; then
		sed -i "s/^arch=\"\(.*\)\"/arch=\"\1 $ARCH\"/" "$f"
		echo "$p: $(grep '^arch=' "$f") (added $ARCH)"
	fi
done

# Config: as the local Duet builds (systemd, PipeWire), device and UI of the target. The channel is
# the checked-out pmaports branch's (pmaports.cfg; is_default_channel = False: pmbootstrap init keeps
# it), its mirrors (Alpine, postmarketOS, the systemd extra repository) pmbootstrap's defaults.
mkdir -p "$(dirname "$CFG")"
cat > "$CFG" <<EOF
[pmbootstrap]
aports = $PMAPORTS
device = $(echo "$DEVICES" | awk '{print $1}')
${KERNEL:+kernel = $KERNEL}
hostname = nura-$TARGET
is_default_channel = False
locale = C.UTF-8
service_manager = $SERVICE_MANAGER
ssh_keys = False
timezone = Europe/Berlin
ui = $UI
user = user
work = $NURA_WORK
jobs = $(nproc)

[providers]
postmarketos-base-ui-audio-backend = postmarketos-base-ui-audio-backend-pipewire

[mirrors]
EOF

# Signing key, before pmbootstrap init: the build chroots trust the keys in config_abuild. In CI it
# is required: every runner would make its own key, and the next job would not trust the packages.
if [ -n "${GITHUB_ACTIONS:-}" ] && { [ -z "${NURA_ABUILD_KEY:-}" ] || [ -z "${NURA_ABUILD_KEY_NAME:-}" ]; }; then
	echo "::error::NURA_ABUILD_KEY and NURA_ABUILD_KEY_NAME secrets are not set (see README: Secrets)"
	exit 1
fi
# The work dir belongs to the user (pmbootstrap writes its log there), config_abuild to
# pmbootstrap's build user (12345), as pmbootstrap sets them up itself
keys="$NURA_WORK/config_abuild"
key_name=
if [ -n "${NURA_ABUILD_KEY:-}" ] && [ -n "${NURA_ABUILD_KEY_NAME:-}" ]; then
	key_name=$NURA_ABUILD_KEY_NAME
	mkdir -p "$NURA_WORK"
	sudo mkdir -p "$keys"
	printf '%s\n' "$NURA_ABUILD_KEY" | sudo tee "$keys/$key_name" >/dev/null
elif ! sudo grep -qs '^PACKAGER_PRIVKEY=' "$keys/abuild.conf"; then
	# Locally (no CI key): a key of the work dir's own, as pmbootstrap's abuild-keygen makes
	# one. pmbootstrap only does that itself when there is no abuild.conf yet, and the CPU
	# baseline below writes one: a fresh work dir (e.g. tools/vm-deploy.sh's per service
	# manager) had no key, and pmbootstrap index failed ("No private key found").
	key_name="pmos@local-$(openssl rand -hex 4).rsa"
	mkdir -p "$NURA_WORK"
	sudo mkdir -p "$keys"
	sudo openssl genrsa -out "$keys/$key_name" 4096 2>/dev/null
fi
if [ -n "$key_name" ]; then
	sudo openssl rsa -in "$keys/$key_name" -pubout -out "$keys/$key_name.pub" 2>/dev/null
	echo "PACKAGER_PRIVKEY=\"/home/pmos/.abuild/$key_name\"" | sudo tee "$keys/abuild.conf" >/dev/null
	sudo chown -R 12345:12345 "$keys"
	sudo chmod 600 "$keys/$key_name"
	# Trusted in the chroots: config_apk_keys is mounted as their /etc/apk/keys. pmbootstrap only
	# copies a key there when it generates one itself (no abuild.conf yet); root-owned like the
	# repository keys it adds
	sudo mkdir -p "$NURA_WORK/config_apk_keys"
	sudo cp "$keys/$key_name.pub" "$NURA_WORK/config_apk_keys/"
	sudo chown root:root "$NURA_WORK/config_apk_keys/$key_name.pub"
	echo "signing key: $key_name"
fi

# CI: pmaports from the Actions cache, brought up to date with origin and without the changes of
# the run that saved it (pinned recipes, overlays, recipe links); pmbootstrap init clones it
# otherwise. Not locally: there it is the user's own checkout. GitLab down (2026-12-18): the cached
# checkout as it is (its main, a warning in the run), so builds go on with a slightly older pmaports.
# A stable channel (NURA_CHANNEL=vYY.MM): its branch, and origin/main beside it (pmbootstrap reads
# channels.cfg from origin/main); edge as before.
if [ -n "${GITHUB_ACTIONS:-}" ] && [ -d "$PMAPORTS/.git" ] && [ "$NURA_CHANNEL" = edge ]; then
	if git -C "$PMAPORTS" fetch -q origin main; then
		git -C "$PMAPORTS" checkout -q -B main FETCH_HEAD
	else
		echo "::warning::pmaports: fetching from GitLab failed, building with the cached checkout"
		git -C "$PMAPORTS" checkout -q -f main 2>/dev/null || git -C "$PMAPORTS" checkout -q -f -B main
	fi
	git -C "$PMAPORTS" reset -q --hard
	git -C "$PMAPORTS" clean -qfd
	echo "pmaports: $(git -C "$PMAPORTS" log -1 --format='%h %cs %s')"
elif [ -n "${GITHUB_ACTIONS:-}" ] && [ -d "$PMAPORTS/.git" ]; then
	b=$PMAPORTS_BRANCH
	if git -C "$PMAPORTS" fetch -q origin "+refs/heads/main:refs/remotes/origin/main" \
		"+refs/heads/$b:refs/remotes/origin/$b"; then
		git -C "$PMAPORTS" checkout -q -f -B "$b" "origin/$b"
	else
		echo "::warning::pmaports: fetching from GitLab failed, building with the cached checkout"
		git -C "$PMAPORTS" checkout -q -f -B "$b" "origin/$b"
	fi
	git -C "$PMAPORTS" reset -q --hard
	git -C "$PMAPORTS" clean -qfd
	echo "pmaports ($NURA_CHANNEL): $(git -C "$PMAPORTS" log -1 --format='%h %cs %s')"
fi
# A stable channel without a checkout yet (locally, or no cache): cloned at the channel's branch
# (all branches fetched: origin/main for channels.cfg), before pmbootstrap init, which would clone
# main (edge) and then offer edge as the default channel. Edge: pmbootstrap init clones it, as before.
if [ "$NURA_CHANNEL" != edge ] && [ ! -d "$PMAPORTS/.git" ]; then
	mkdir -p "$(dirname "$PMAPORTS")"
	git clone -q --branch "$PMAPORTS_BRANCH" https://gitlab.postmarketos.org/postmarketOS/pmaports.git "$PMAPORTS"
	echo "pmaports ($NURA_CHANNEL): $(git -C "$PMAPORTS" log -1 --format='%h %cs %s')"
fi
# CI, a stable channel: pmbootstrap 3.12.1 doesn't know Alpine v3.25 yet (its apk_tools_min_version
# has no "v3.25": "KeyError: 'v3.25'" when it sets up a chroot, sets run 52006861567; 3.13.0 adds it
# with 3.0.11-r0). The channel's Alpine release (channels.cfg's mirrordir_alpine) gets edge's
# minimum; idempotent. Edge: untouched. Drop with a pmbootstrap update to >= 3.13.0.
if [ -n "${GITHUB_ACTIONS:-}" ] && [ "$NURA_CHANNEL" != edge ]; then
	alpine=$(git -C "$PMAPORTS" show origin/main:channels.cfg |
		awk -v c="[$NURA_CHANNEL]" '$0 == c {f = 1; next} /^\[/ {f = 0} f && /^mirrordir_alpine=/ {sub(/^[^=]*=/, ""); print}')
	pmb_py=$(head -n 1 "$(command -v pmbootstrap)" | sed 's/^#!//')
	ALPINE=$alpine "$pmb_py" - <<'EOP'
import os
import pmb.config as c
alpine = os.environ["ALPINE"]
path = c.__file__
if not alpine:
    print("pmbootstrap: no Alpine release for the channel in channels.cfg, apk_tools_min_version not patched")
elif alpine in c.apk_tools_min_version:
    print(f"pmbootstrap: apk_tools_min_version has {alpine}")
else:
    s = open(path).read()
    head = "apk_tools_min_version = {\n"
    assert s.count(head) == 1, "pmbootstrap's apk_tools_min_version changed: check scripts/setup.sh"
    edge = c.apk_tools_min_version["edge"]
    s = s.replace(head, head + f'    "{alpine}": "{edge}",  # nura-builds (scripts/setup.sh)\n', 1)
    open(path, "w").write(s)
    print(f"pmbootstrap: apk_tools_min_version: {alpine} {edge} added", path)
EOP
fi
if [ "$NURA_CHANNEL" != edge ]; then
	ch=$(sed -n 's/^channel=//p' "$PMAPORTS/pmaports.cfg")
	[ "$ch" = "$NURA_CHANNEL" ] ||
		{ echo "setup.sh: pmaports ($PMAPORTS) is on channel '$ch', not $NURA_CHANNEL" >&2; exit 1; }
fi

# Overlays: the target's recipe directories (with an APKBUILD) copied over the same path in
# pmaports (OVERLAY, or OVERLAY_<arch>, in the target file), other copies of the recipe (e.g. an
# archived one) removed; their list goes to $NURA_WORK/nura-overlays for pin-binary.sh. Before
# pmbootstrap init: it asks about an archived device (no by default) and must see the overlay's.
# A stable channel: the same overlay, then the channel's own beside it if there is one
# (<OVERLAY>-<channel>, e.g. overlays/nura-v26.12: recipes only that channel's pmaports needs, such
# as v26.12's kernel name for the Duet; docs/ci-plan.md "Channels: edge and v26.12").
mkdir -p "$NURA_WORK"
: > "$NURA_WORK/nura-overlays"
overlays=${OVERLAY:-}
if [ -n "$overlays" ] && [ "$NURA_CHANNEL" != edge ] && [ -d "$here/$OVERLAY-$NURA_CHANNEL" ]; then
	overlays="$overlays $OVERLAY-$NURA_CHANNEL"
fi
for overlay in $overlays; do
	[ -d "$PMAPORTS/.git" ] || git clone -q https://gitlab.postmarketos.org/postmarketOS/pmaports.git "$PMAPORTS"
	(cd "$here/$overlay" && find . -name APKBUILD | sed 's|^\./||; s|/APKBUILD$||') |
	while read -r dir; do
		(cd "$PMAPORTS" && find . -mindepth 2 -maxdepth 3 -type d -name "$(basename "$dir")" \
			! -path "./.git/*" ! -path "./extra-repos/*") | sed 's|^\./||' |
		while read -r other; do
			[ "$other" = "$dir" ] || { rm -rf "${PMAPORTS:?}/$other"; echo "overlay: removed $other"; }
		done
		rm -rf "${PMAPORTS:?}/$dir"
		mkdir -p "$PMAPORTS/$(dirname "$dir")"
		cp -r "$here/$overlay/$dir" "$PMAPORTS/$dir"
		echo "$dir" >> "$NURA_WORK/nura-overlays"
		echo "overlay: $dir${overlay#"$OVERLAY"}"
	done
done

# Initialise: every question answered with the default from the config (with a time limit: a
# question whose default isn't accepted would be asked again forever)
if [ ! -f "$NURA_WORK/version" ]; then
	yes "" | timeout 900 pmbootstrap -c "$CFG" init || true
	[ -f "$NURA_WORK/version" ] || { echo "pmbootstrap init failed" >&2; exit 1; }
fi

# The CPU baseline per architecture (armv7: NEON, VFPv4) into the build user's abuild.conf
"$here/scripts/abuild-cpu.sh" "$NURA_WORK"

# pmbootstrap's apk.static pinned to an older apk-tools while the newest can't install systemd
# 262 into the build chroots (scripts/apk-static-pin.sh)
"$here/scripts/apk-static-pin.sh" "$NURA_WORK"

# Recipe directories into pmaports
aports=$(pmbootstrap -c "$CFG" config aports)
ln -sfn "$here/aports" "$aports/nura-builds"
# A stable channel's own recipes (channels/<channel>/, e.g. backports of Alpine edge's testing
# packages its Alpine release lacks); never on edge
rm -f "$aports/nura-builds-channel"
cr=$(channel_recipes)
[ -z "$cr" ] || { ln -sfn "$cr" "$aports/nura-builds-channel"; echo "channel recipes: ${cr#"$here/"}"; }
# Device packages and their boot loaders (devices/): each into device/testing/, where pmbootstrap
# looks for devices (pmbootstrap init skips unknown categories such as device/nura-builds)
for d in "$here"/devices/*/; do
	[ -f "$d/APKBUILD" ] || continue
	ln -sfn "${d%/}" "$aports/device/testing/$(basename "$d")"
done
# (several directories, comma-separated in REPOS: each linked into aports/<repo>/, e.g. zrythm's
# recipes without its own copy of Qt, which nura-builds' aports/qt6 has)
echo "$REPOS" | while read -r name url branch recipes; do
	[ -n "$name" ] && [ "$recipes" != "-" ] || continue
	case $recipes in
	*,*)
		[ -L "$aports/$name" ] && rm "$aports/$name"
		rm -rf "${aports:?}/$name" && mkdir -p "$aports/$name"
		for r in $(echo "$recipes" | tr ',' ' '); do
			ln -sfn "$NURA_SRC/$name/$r" "$aports/$name/$(basename "$r")"
		done ;;
	*) ln -sfn "$NURA_SRC/$name/$recipes" "$aports/$name" ;;
	esac
done

# Recipes of packages the distribution has now on this architecture (sets/dropped.sh): hidden
# from pmbootstrap here by "!<arch>" in their arch= (in this checkout only; the recipes stay for
# the other architectures, and their hashes for the plan unchanged). Otherwise a recipe with a
# higher pkgrel than the distribution's package (qt6-qtwayland 6.12.0-r1 vs Alpine's r0) would be
# built instead of using the distribution's.
for origin in $("$here/scripts/dropped.sh"); do
	for f in "$here"/aports/*/"$origin"/APKBUILD "$here"/aports/"$origin"/APKBUILD; do
		[ -f "$f" ] || continue
		grep -q "^arch=\".*!$ARCH" "$f" && continue
		sed -i "s/^arch=\"\(.*\)\"/arch=\"\1 !$ARCH\"/" "$f"
		echo "${f#"$here/"}: $(grep '^arch=' "$f") (sets/dropped.sh)"
	done
done

# Device packages (kernel, ...) at the versions postmarketOS has built, not newer recipes
"$here/scripts/pin-binary.sh"

restore_packages
