# Release manifests

zynthian-ease releases are cut in **hjanetzek/zynthian-ease** (`releases/release.yml`, its
workflows `release.yml` and `release-report.yml`, and
[releases/README.md](https://github.com/hjanetzek/zynthian-ease/blob/main/releases/README.md):
how to cut one, the secrets, the merged release file). nura-builds is one of the builders. It
builds the requested commits and writes a **build manifest**: per component the source
repository, the exact commit, the branch or tag it came from, and the packages (name, version,
architecture); for images also the files (size, sha256) and the packages in them. zynthian-ease
merges the builders' manifests into `releases/<release>.json` and sets the `ease-YYYY-MM-DD[-N]`
tags. The builders don't tag anything.

Written by `scripts/release-manifest.py`. arch-builds has a copy of it
(`tools/release-manifest.py`); keep the two alike.

## When and where

| Run | Manifest | Where |
|---|---|---|
| `ease-release.yml` (repository_dispatch `ease-release` from zynthian-ease, or by hand with the same JSON) | the build manifest of the release `<key>` (`ease-YYYY-MM-DD[-N]`; a dry run's `<name>.dry-<run id>`, with `"dry_run": true`) | release [`ease-manifests`](https://github.com/hjanetzek/nura-builds/releases/tag/ease-manifests): `<key>.json`. The older `ease-2026-12-13.json` and `latest.json` there came from the earlier release path (below), and `latest.json` isn't updated any more |
| `zynthian.yml` with `images=true` (the release's x86_64 run, the weekly x86_64 run, Pi images by hand) | an image build manifest (`"release": null`), with this architecture's packages and images | the image release beside the images (`zynthian-latest`, armv7: `zynthian-armv7-latest`) as `build-manifest-<arch>.json`; with `release` also the dated release `zynthian-<date>-<run>`. Also the artifact `image-manifest-<arch>` (the images part only), which `ease-release.yml` reads |
| arch-builds `ease-release.yml` | its build manifest of the same release (same format, Arch versions, no images) | release `ease-manifests` in hjanetzek/arch-builds, `<key>.json` |

Manifests are uploaded as files to the release. The release's notes are not changed:
`zynthian-latest`'s notes are the Pi testers' guide (`NURA_IMAGE_NOTES` /
`NURA_IMAGE_KEEP_NOTES` in `zynthian.yml`). `ease-manifests` is a separate release, so that
`zynthian-latest` keeps only the current images.

**zynthian-ui `main` pushes** (`zynthian-release.yml`, dispatched by zynthian-ui's CI) are no
longer releases (confirmed by the user, 2026-12-13). They build and publish the `main` packages
for all three architectures and the QEMU image as before, so devices that follow the package
repository get `main`. They write no manifest and set no tags. Releases are cut only in
zynthian-ease. zynthian-ui `testing` pushes still build `zynthian-ui-testing` directly
(`zynthian-testing.yml`). Until 2026-12-13 that
run was the release: it wrote `ease-<date>.json` and tagged nura-builds and the owned
repositories (`EASE_TAG_TOKEN`, `EASE_REPO_TOKEN` here; neither is used any more). arch-builds'
`zynthian-release.yml` likewise no longer writes `arch-<date>.json`.

## What `ease-release.yml` does

1. **The request** (zynthian-ease's `client_payload`): `release`, `key`, `dry_run`, `spec` (the
   zynthian-ease commit), `report_to`, `components` (`{name: {repo, ref, commit}}`, resolved once
   in zynthian-ease, so both builders get the same commits) and `builder` (`name`, `arches`,
   `images` per architecture). It is checked strictly (names, SHAs, architectures), and an
   invalid one fails the run.
2. **The recipes** (`scripts/recipe-move.py`, "Recipe moves" below): every recipe-pinned
   component (zynthian-jalv, fm1player-lv2, edrumsynth-lv2, mdt-va-lv2, anton-ctrl,
   drivenbymoss)
   whose recipe is at another commit is moved to the requested one, one commit per recipe
   (`<pkg> <version>: <repo> commit <sha> (ease-release <key>)`). A real run pushes the commits
   to `main` (retried from a fresh `main` when it moved meanwhile). A dry run pushes them to the
   temporary branch `ease-dry-run/<key>`, which the run deletes at the end. Every build below runs
   on that ref. A commit older than the recipe's fails the run here.
3. **The components** (`release-manifest.py pins`): the target's checkouts (`REPOS` in
   `targets/zynthian.sh`: zynthian-ui, zyncoder, zynthian-packages, zynthian-webconf, uniwidgets, zynthian-ui-tomita: strand/port) are built at
   the requested commits. A checkout the request doesn't name is built at its branch's head (a
   warning). Every other component needs a recipe of that name whose source in that repository is
   now pinned at exactly the requested commit (a tag is resolved for the comparison). If one
   isn't (no recipe, or no `recipe-move.py` handler for it), the run fails before building, with a
   message that names the recipe.
4. **The moved recipes of package sets** (all of them: none is built by the target's stages):
   `sets.yml` with only those packages, on the ref of step 2 (`main`: built and published; the dry
   run's branch: built, not published), watched. It runs before the target, so that the images
   get the new plugins.
5. **Build**: `zynthian.yml` for each requested architecture with the checkouts' SHAs,
   `reason=<key>` (the title `zynthian <arch> <zynthian-ui SHA> (<key>)` and its own concurrency
   group, so pushes and the weekly runs don't cancel a release's runs) and `images` and `devices`
   from the request (x86_64: `qemu-amd64`, the QEMU image). In a **dry run** `dry-run=true`: the
   packages and images are built as the runs' artifacts and `zynthian.yml`'s publish job is
   skipped.
6. **Packages**: per architecture the sets run's packages (artifacts `new-<set>-<arch>`) and the
   target run's (`new-zynthian-<arch>`) on top of the published `APKINDEX.tar.gz`. That is the
   index the manifest lists. In a dry run it is what the repository would have, and in a real run
   it is what was published (a package a newer build has replaced since is a warning). Every
   architecture must have built zynthian-ui, and every moved recipe at its new version (on the
   architectures its `arch` has). The checkouts' commits (`sources.txt` from the run) must be the
   requested ones.
7. **Images**: a real run's from the x86_64 run's `image-manifest-x86_64` artifact, a dry run's
   computed from the image artifacts. A release whose request names images fails without them.
8. **Manifest**: `generate` from the recipes at the builds' nura-builds commit, uploaded to
   `ease-manifests` as `<key>.json`.
9. **Report** (also when a step failed or the run was cancelled): repository_dispatch `ease-built`
   to `report_to` with `{release, key, builder, status, manifest_url, run_url, dry_run}` (secret
   `EASE_REPORT_TOKEN`). Without the secret the run ends red, and zynthian-ease's request goes
   stale after 30 hours.

Runs of `ease-release.yml` queue (`concurrency: ease-release`). By hand, for testing a builder
without zynthian-ease (empty `report_to`: no report):

```sh
gh workflow run ease-release.yml -R hjanetzek/nura-builds -f payload="$(cat payload.json)"
```

## Recipe moves

`scripts/recipe-move.py` (arch-builds: `tools/recipe-move.py`, the same file; keep the copies
alike) moves recipes to a release's commits: `--components components.json` (the request's), or
by hand `recipe-move.py fm1player-lv2=hjanetzek/fm1player-zynthian@device-panel`. It edits the
recipes in the checkout, and with `--commit` commits each one. Components that are the target's
checkouts (`--target zynthian`), that have no recipe, or whose recipe is at the commit already are
left alone.

- **Only forward.** GitHub's compare of the recipe's commit and the requested one must say
  `ahead` (`diverged`, e.g. after a force push, is moved with a warning if the version still goes
  up). An older commit fails with `... is older than the recipe's ...: versions only go up`.
  apk and pacman don't downgrade, and a recipe moved back would need a version scheme per
  release (release-channels.md, "Rollback"). Roll back by fixing forward (revert, then release).
- **Versions** follow each recipe's scheme (`HANDLERS` in the script):

  | Component | Scheme | Moved |
  |---|---|---|
  | zynthian-jalv | git-date | `_commit`, `pkgver` `1.12.1_git<commit date>` |
  | fm1player-lv2 | git-date + pins | `_commit`, `pkgver` `0.2.2_git<date>`, and the firmware archives: the `_fm1vst`, `_zen1`, ... variables follow `firmware-sources.txt` at the new commit. A firmware repository added or removed there fails: edit the recipe by hand |
  | edrumsynth-lv2 | release | `_commit`, `pkgver` from `lxrdrums/CMakeLists.txt`'s `project(... VERSION x.y.z)` |
  | mdt-va-lv2 | git-date | `_commit`, `pkgver` `<va/CMakeLists.txt's version>_git<date>` |
  | drivenbymoss | p-time | `_commit`, `pkgver` `<Cargo.toml's version>_p<commit date-time, YYYYMMDDhhmmss>` (also drivenbymoss-release.yml's move) |
  | norns | p-time + submodules + file_pins | `_commit`, `pkgver` `<update/version.txt>_p<commit date-time>`, the git submodules' archives (`_crone_softcut`, `_third_party_link`, its `_third_party_link_modules_asio_standalone`, ...: the gitlinks at the new commit, only the ones the recipe has) and `_libmonome` (the commit `linux/README.md` names); also norns-release.yml's move (arch-builds: track-branches.sh's flag `move`) |
  | ease-mpe | git-time | arch-builds only (here a checkout of the zynthian target): `_commit`, `pkgver` `<native/meson.build's project() version>_git<commit date-time>`, by arch-builds' ease-mpe-release.yml and track.yml (track-branches.sh's flag `move`) |
  | anton-ctrl | tool | `scripts/anton-ctrl-recipe.py --release` (arch-builds: `tools/anton-ctrl-recipe.sh --if-newer`): the whole recipe from anton-ctrl's own packaging, `<pkgver>_git<commit time>` |

  The date is the commit's committer date in UTC. A new `pkgver` starts at `pkgrel` 0
  (arch-builds: 1). A version that doesn't go up (a second commit on the same day, or the same
  release version) keeps `pkgver` and bumps `pkgrel`. Other recipes with `_commit` and a
  `pkgver` ending in `_git<YYYYMMDD>` are moved as git-date. A recipe without a handler fails, and
  `pins` names it.
- **Checksums**: every source whose URL changed is downloaded, checked to unpack and hashed into
  `sha512sums` (APKBUILD: the file name on the line follows too).
- **Dry runs** move on their temporary branch only. A real run whose build fails afterwards
  leaves the moved recipes on `main`. That is harmless: the versions only went up, and the next
  set build publishes them.

Locally, on a scratch worktree (not the working checkout):

```sh
git worktree add --detach out/rm-test main && cd out/rm-test
scripts/recipe-move.py --target zynthian --components components.json   # {name: {repo, commit, ref}}
scripts/recipe-move.py mdt-va-lv2=hjanetzek/mdt-lv2@main                 # one component
```

## Format (schema 1)

```json
{
 "schema": 1,
 "release": "ease-2026-12-14",          // null for an image build manifest
 "date": "2026-12-13T17:28:44Z",        // when the manifest was written (UTC)
 "builder": {
  "repo": "hjanetzek/nura-builds",
  "url": "https://github.com/hjanetzek/nura-builds",
  "commit": "9e89514717d824792f28b709542c9d2c1e50e5ad",   // the builds' nura-builds commit
  "run": "https://github.com/hjanetzek/nura-builds/actions/runs/...",   // the release run
  "runs": [{"arch": "x86_64", "run": "...", "commit": "9e89514717d8..."}]   // the build runs
 },
 "trigger": {"component": "zynthian-ease", "commit": "<the spec's zynthian-ease commit>"},
 "dry_run": true,                       // only in a dry run's manifest
 "arches": ["aarch64", "armv7", "x86_64"],
 "components": [
  {
   "name": "zynthian-webconf",          // the recipe's pkgname (the packages' origin)
   "from": "checkout",                  // checkout | recipe | builder | tarball
   "recipe": "https://github.com/hjanetzek/zynthian-webconf/tree/12fe9c0a.../nura",
   "recipe_version": null,              // pkgver-rpkgrel of the recipe in nura-builds, if there
   "repo": "https://github.com/hjanetzek/zynthian-webconf",
   "owned": true,
   "commit": "12fe9c0a2f3638b3165693196aa5af56442005b0",
   "ref": "ease",                       // the branch or tag, if known
   "packages": [
    {"name": "zynthian-webconf", "version": "2610_p20261213165419-r2", "arch": "aarch64"},
    {"name": "zynthian-webconf-openrc", "version": "2610_p20261213165419-r2", "arch": "aarch64"}
   ]
  },
  {
   "name": "uniwidgets", "from": "recipe", "recipe": "aports/zynthian/uniwidgets",
   "recipe_version": "0.2.0-r0", "repo": "https://github.com/hjanetzek/uniwidgets", "owned": true,
   "commit": "8ef3fde5d420bc6960dabe53b9f28d0b7e6fc868", "ref": "v0.2.0", "packages": ["..."]
  },
  {
   "name": "zynthian-data", "from": "recipe", "recipe": "aports/zynthian/zynthian-data",
   "recipe_version": "2610_git20261030-r5", "repo": "https://github.com/zynthian/zynthian-data",
   "owned": false, "commit": "271e9188cc6bcbd5ff89ba27d1b312a8c68a3417", "ref": null,
   "sources": [{"repo": "https://github.com/zynthian/zynthian-help", "owned": false,
                "commit": "e6f0305b2a4707db46c4618580ad045d53f6a58f", "ref": null}],
   "packages": ["..."]
  },
  {
   "name": "postmarketos-ui-zynthian", "from": "builder",
   "recipe": "aports/zynthian/postmarketos-ui-zynthian", "recipe_version": "1-r32",
   "repo": "https://github.com/hjanetzek/nura-builds", "owned": true,
   "commit": "9e89514717d8...", "ref": null, "packages": ["..."]
  }
 ],
 "images": [
  {
   "name": "zynthian-qemu-amd64.img.zst", "size": 1054667760, "sha256": "...",
   "date": "2026-12-13T17:28:38Z", "arch": "x86_64",
   "packages": [{"name": "abseil-cpp-int128", "version": "20260817.0-r0", "arch": "x86_64"}, "..."]
  }
 ],
 "notes": ["postmarketos-ui-zynthian (x86_64): published 1-r31, the recipe has 1-r32 (its last build failed, or it is pending)"]
}
```

(The `//` comments are only here; the file is plain JSON.)

- **`from`**: `checkout` means built with `--src` from a checkout of `REPOS` (zynthian-ui,
  zyncoder, zyncoder-hw, zynthian-packages, zynthian-webconf, uniwidgets, zynthian-ui-tomita). The commit is what the build
  checked out, and the version is the build's (`2610_p<time>`), not the recipe's. `recipe` means
  the recipe's sources: the git-hosted source whose repository is the recipe's `url` is the
  primary one, and the others are listed in `sources`. The commit is the pinned `_commit`, or a
  tag resolved with `git ls-remote` (`ref` keeps the tag). For the kernels it is `_fork_commit`,
  with `ref` set to `_fork_branch`. `builder` means a recipe with only files in nura-builds; its
  commit is nura-builds'. `tarball` means a source tarball that isn't on a git host (kernel.org,
  PyPI, ...); `url` holds it and there is no commit.
- **`packages`**: for each architecture, the newest build of each package of that origin in the
  published index. An index can keep older versions. `arch` is the repository's architecture.
- **`notes`**: when a recipe's main package is published at another version than the recipe's,
  the build failed or is still pending (set builds are green with failed packages:
  `KEEPGOING`). A tag or branch that couldn't be resolved also gets a note.
- **`images[].packages`**: the image rootfs' apk database. `scripts/image.sh` writes it next to
  the image as `<target>-<device>.packages.txt` (`name version arch`). All kits of a device
  share it.
- **`owned`**: GitHub/Codeberg owner hjanetzek. zynthian-ease tags only the release's spec
  components in its tagged set (and the builders); the manifest's other owned repositories
  (`linux`, `mdt`, `teensy-audio`, `circle`, `amyx`, ...) and third-party sources are recorded,
  not tagged.
- A build manifest has no `tags` any more (until 2026-12-13 it listed the tags nura-builds set).

## Tags and secrets

zynthian-ease sets the tags (`tools/ease-release.py`, `TAGGED` there: zynthian-ui, zyncoder,
zynthian-webconf, zynthian-packages, uniwidgets, jalv, mdt-lv2, anton-ctrl, fm1player-zynthian,
plus nura-builds and arch-builds at the builders' commits). The secrets are described in its
`releases/README.md`:

| Secret | In | Access (fine-grained PAT, owner hjanetzek) |
|---|---|---|
| `EASE_REPORT_TOKEN` | nura-builds, arch-builds | **Contents: read and write** on `hjanetzek/zynthian-ease` (repository_dispatch `ease-built`) |
| `EASE_DISPATCH_TOKEN` | zynthian-ease | **Contents: read and write** on `hjanetzek/nura-builds`, `hjanetzek/arch-builds` (repository_dispatch `ease-release`) |
| `EASE_TAG_TOKEN` | zynthian-ease | **Contents: read and write** on the nine repositories above and `hjanetzek/nura-builds`, `hjanetzek/arch-builds` |

`EASE_TAG_TOKEN` and `EASE_REPO_TOKEN` in nura-builds are no longer used and can be deleted
(`gh secret delete EASE_TAG_TOKEN -R hjanetzek/nura-builds`, likewise `EASE_REPO_TOKEN`).

## arch-builds

arch-builds' `ease-release.yml` gets the same request. It moves its tracked recipes (zynthian-ui,
zyncoder, zynthian-webconf, zynthian-packages, zynthian-jalv, uniwidgets: `track-branches.sh --ref`) to the
requested commits, and the recipe-pinned ones with `tools/recipe-move.py` (as here): on `main`,
or for a dry run on a temporary branch `ease-dry-run/<key>`. It checks every recipe as
nura-builds does (`pins`), builds what isn't published at the
recipe's version (`build.yml`, published unless it is a dry run), then runs the published check
and the factory snapshot test. Finally it writes its manifest in the same format: components from
`pkgs/` at the recipe commit, and packages with Arch versions from `arch-builds.db` of `x86_64` and
`aarch64`. A dry run's manifest lists the published (older) packages of the moved components,
with a note. The manifest goes to release `ease-manifests` in hjanetzek/arch-builds as
`<key>.json`, and arch-builds reports back like nura-builds. Both builders build the same
commits, so zynthian-ease checks each component's commit in both manifests.

## Locally

```sh
for a in aarch64 x86_64 armv7; do gh release download $a -p APKINDEX.tar.gz -O /tmp/APKINDEX-$a.tar.gz; done
scripts/release-manifest.py generate --target zynthian \
  --index aarch64=/tmp/APKINDEX-aarch64.tar.gz --index x86_64=/tmp/APKINDEX-x86_64.tar.gz \
  --index armv7=/tmp/APKINDEX-armv7.tar.gz --release ease-test -o /tmp/manifest.json
scripts/release-manifest.py pins --target zynthian --components components.json   # {name: {repo, commit, ref}}
```

Without `--sources`/`--checkout`, a checkout's commit is its branch head *now*, which may be
newer than the published package. `--no-resolve` skips `git ls-remote` (tags then have no
commit). `pins` only reads (`git ls-remote` for tags).
