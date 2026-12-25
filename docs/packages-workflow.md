# Test packages without publishing: packages.yml

`.github/workflows/packages.yml` builds packages by name on the published package repository of
one architecture (release `<arch>`: Qt, PySide, the plugins) and uploads the built `.apk` files as
**one artifact** of the run. It publishes nothing: no release, no index, no commit. The packages
are signed with the repository's key (`keys/nura-builds-ci.rsa.pub`), which Nura devices trust
already, so `sudo apk add ./*.apk` installs them without `--allow-untrusted`.

Typical use: a build of several components from branches or commits for one device (the Duet:
zynthian-ui, zyncoder, anton-ctrl and clapjack in one run), or a new recipe on a branch
(`--ref my-branch`; `plugin.yml` calls it per package on `plugin-*` branches).

## Inputs

| Input | Default | Meaning |
|---|---|---|
| `packages` | – | pkgnames, space separated, built in this order (forced; missing or outdated dependencies from the recipes too). `PKG=@REPO`: from the target's checkout `REPO` (pmbootstrap `--src`, as the stages build it), e.g. `zynthian-ui-testing=@zynthian-ui`. A `--src` build doesn't build its missing dependencies: list them first (`zyncoder-testing=@zyncoder` before `zynthian-ui-testing=@zynthian-ui`). |
| `target` | `zynthian` | `targets/<target>.sh`: its checkouts (`REPOS`) and stage seeds. The seed of every stage that builds one of the packages runs first: `zynthian-testing`'s writes the `zynthian-ui-testing`, `zyncoder-testing` and `zyncoder-hw-testing` recipes (scripts/zynthian-ui-testing.sh), `zynthian`'s the distfiles of zynthian-ui's `--src` build. |
| `zynthian-ui-ref`, `zyncoder-ref` | empty: the target's branch | branch, tag or commit (also abbreviated: resolved through GitHub's API) of these checkouts. `zynthian`: `main` / `ease`; `zynthian-testing`: `testing` / `testing`. |
| `recipe-refs` | empty | recipes moved for this build: `NAME=REF` (the repository the recipe builds from, e.g. `anton-ctrl=359534d`, `clapjack=main`) or `NAME=OWNER/REPO@REF` (another repository, e.g. a fork). REF: branch, tag or commit (also abbreviated). Moved in the job's checkout only (`scripts/recipe-refs.py` → `scripts/recipe-move.py` without `--commit`), before anything slow; these packages are built first (listing them in `packages` too is not needed; there they are built in that place). The target's checkouts (zynthian-ui, zyncoder, uniwidgets, ...) aren't recipes and fail here: use the ref inputs. |
| `reason` | empty | free text shown in the run's title, to find the run (below). |
| `arch` | `aarch64` | `aarch64`, `x86_64` or `armv7` |
| `image` | empty | then an image for this device (e.g. `zynthian-rpi4`) from the release and these packages: artifact `image-<run id>-<device>` |

`recipe-refs` follows recipe-move.py's rules: the new commit must be newer than the recipe's
(GitHub's compare says `ahead`; `diverged`, e.g. a branch that doesn't contain the recipe's commit,
is moved with a warning when its version comes out higher). **An older commit fails** the run in
its first step (`... is older than the recipe's ...: versions only go up`): apk would see the test
package as older than the one on the device. A ref at the recipe's own commit leaves the recipe
as it is (the package is still built, at the recipe's version).

Run title: `packages <arch> <target>: <packages> <recipe-refs> <reason>`.

## Artifact

`packages-<run id>`: every `.apk` the run built (the listed packages, their subpackages such as
`-dbg` and `-dev`, and dependencies whose recipes were newer than the published packages), plus
`log.txt` (pmbootstrap's log). Kept 7 days. (`plugin.yml` names its per-package artifacts
`packages-<run id>-<package>`.)

## Versions

- `--src` builds (`PKG=@REPO`): `<recipe's pkgver base>_p<build time, UTC>-r<pkgrel>`, newer than
  every earlier build whatever the branch's history (e.g.
  `zynthian-ui-testing-2610_p20261225110823-r5`, `zyncoder-testing-2610_p20261225110813-r2`).
- `recipe-refs`: their recipe-move version: anton-ctrl `<pkgver>_git<commit time YYYYMMDDhhmmss>-r0`
  (`anton-ctrl-0.1.0_git20261225084640-r0` for ee73559cb), clapjack (git-date)
  `0.1.0_git<commit date>-r0`, or the recipe's pkgver with pkgrel + 1 when the date stays the same
  (`clapjack-0.1.0_git20261225-r1` for main at 0bf8d34 over the recipe's d7e31c6, the same day).
  The published package can later get the same version (main's recipe moved to that commit, or
  for git-date recipes to another commit of the same day): apk keeps the installed test build
  then (Rollback, below).
- everything else: the recipe's version.

## The Duet example

aarch64, target `zynthian-testing`, zynthian-ui at `686cc2deb` (branch anton-n3), zyncoder
`testing`, anton-ctrl at `359534d`, clapjack at `main`'s head. The refs must be pushed to GitHub
first: the run checks out and downloads from there.

```sh
R=hjanetzek/nura-builds
ID=duet-$(date +%s)                  # your id, to find the run
gh workflow run packages.yml -R $R --ref main \
  -f arch=aarch64 -f target=zynthian-testing \
  -f zynthian-ui-ref=686cc2deb -f zyncoder-ref=testing \
  -f packages="zyncoder-testing=@zyncoder zynthian-ui-testing=@zynthian-ui" \
  -f recipe-refs="anton-ctrl=359534d clapjack=main" \
  -f reason="$ID"
# the run: the newest packages.yml run whose title contains the id (it shows up a few seconds after
# the dispatch: poll)
RUN=$(gh run list -R $R -w packages.yml -e workflow_dispatch -L 20 --json databaseId,displayTitle \
  --jq "[.[] | select(.displayTitle | contains(\"$ID\"))][0].databaseId // empty")
gh run watch "$RUN" -R $R --exit-status --interval 60 >/dev/null
mkdir -p "pk-$RUN" && gh run download "$RUN" -R $R -n "packages-$RUN" -D "pk-$RUN"
```

With a nura-builds checkout, `scripts/dispatch-run.sh` does the dispatch and the search (it waits
until the branch has the given commit, passes its own unique marker as `-f reason=...` and prints
the run's id on stdout with `--no-watch`):

```sh
RUN=$(GITHUB_REPOSITORY=hjanetzek/nura-builds scripts/dispatch-run.sh --marker reason --no-watch \
  packages.yml main "$(gh api repos/hjanetzek/nura-builds/commits/main --jq .sha)" \
  -f arch=aarch64 -f target=zynthian-testing ... )
```

(Newer gh also prints the new run's URL on `gh workflow run`'s stdout: its last path element is
the run id.) The run takes about 6 to 10 minutes (test run 51774791804, 2026-12-25: 6 min 20 s
from the dispatch to green, of which 2 min setup and the published repository, 4.5 min the five
builds); a few seconds pass before it is listed.

Install on the Duet:

```sh
scp pk-$RUN/*.apk duet:/tmp/pk/
ssh duet 'cd /tmp/pk && sudo apk add ./*.apk'
```

Leave out what the device shouldn't get: `-dbg` packages (debug symbols; a testing build's
`-dbg` and the release's own the same files), `-dev`, `zyncoder-hw-testing` (zynthian kits only; on
aarch64 only built when listed). Their dependencies (e.g. clapjack's libx11, Qt for anton-ctrl)
come from the device's repositories, so the device needs its usual repositories reachable.
zynthian-ui-testing provides zynthian-ui and zyncoder-testing provides zyncoder: on a device with
the release zynthian-ui, apk swaps them in the same transaction (zynthian-ui's
`tools/switch_ui.sh`). zynthian-ui-testing conflicts with an anton-ctrl or clapjack older than it
needs (`!anton-ctrl<...`): install those from the same artifact.

## Rollback

The test packages' versions are higher than the repository's (`_p<build time>`, the moved
recipes' versions), so `apk upgrade` keeps them until the repository has newer ones. Back to the
repository's:

- a testing build of zynthian-ui-testing/zyncoder-testing: the next `zynthian-testing.yml`
  publish is newer (its `_p` time is later): `sudo apk upgrade`.
- a package at a given version from the repository: `apk policy NAME` lists the versions,
  `sudo apk add NAME=VERSION` installs one (also lower).
- the repository's package at the same version as the installed test build (see Versions):
  apk sees nothing to do; download the repository's file
  (`https://github.com/hjanetzek/nura-builds/releases/download/aarch64/NAME-VERSION.apk`) and
  `sudo apk add ./NAME-VERSION.apk` (`apk fix -r` doesn't reliably replace it).
- the release UI instead: `sudo apk del zynthian-ui-testing zyncoder-testing; sudo apk add zynthian-ui`
  (or zynthian-ui's `tools/switch_ui.sh`).
