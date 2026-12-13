# Release manifests

A release manifest says what a zynthian-ease release was built from: per component the source
repository, the exact commit, the branch or tag it came from, and the packages (name, version,
architecture) that the package repository had afterwards; for images also the files (size,
sha256) and the packages in them. Owned source repositories get a tag `ease-YYYY-MM-DD[-N]` at
the recorded commit. That keeps the commit reachable after force pushes (the strand model:
zynthian-ui's `main` is rewritten when work is placed).

Written by `scripts/release-manifest.py`. arch-builds has a copy of it
(`tools/release-manifest.py`); keep the two alike.

## When and where

| Run | Manifest | Where |
|---|---|---|
| `zynthian-release.yml` (a zynthian-ui `main` push that passed its tests, or by hand) | the release manifest `ease-YYYY-MM-DD[-N]` | release [`ease-manifests`](https://github.com/hjanetzek/nura-builds/releases/tag/ease-manifests): `<name>.json`, with `latest.json` as a copy of the newest |
| `zynthian.yml` with `images=true` (the release's x86_64 run, the weekly x86_64 run, Pi images by hand) | an image build manifest (`"release": null`, no tags), with this architecture's packages and images | the image release beside the images (`zynthian-latest`, armv7: `zynthian-armv7-latest`) as `build-manifest-<arch>.json`; with `release` also the dated release `zynthian-<date>-<run>`. Also the artifact `image-manifest-<arch>` (the images part only), which `zynthian-release.yml` reads |
| arch-builds `zynthian-release.yml` | the Arch manifest `arch-YYYY-MM-DD[-N]` (same format, Arch versions, no images, no tags) | release `ease-manifests` in hjanetzek/arch-builds |

Manifests are uploaded as files to the release. The release's notes are not changed:
`zynthian-latest`'s notes are the Pi testers' guide (`NURA_IMAGE_NOTES` /
`NURA_IMAGE_KEEP_NOTES` in `zynthian.yml`). `ease-manifests` is a separate release, so that
`zynthian-latest` keeps only the current images.

**zynthian-ease** (the website, github.com/hjanetzek/zynthian-ease): for now, copy a release's
manifest by hand to `releases/<name>.json` there. That path is outside `docs/`, so MkDocs doesn't
render it. Once the secret `EASE_REPO_TOKEN` exists, the step "Manifest to zynthian-ease" in
`zynthian-release.yml` commits the file itself (contents API, one commit per release). Without
the secret the step only says so in the summary.

## What a release run does

1. **Source commits**: `release-manifest.py resolve` resolves the checkouts of
   `targets/zynthian.sh` (`REPOS`) to commits: zynthian-ui at the dispatched SHA, zyncoder,
   zynthian-packages and zynthian-webconf at their branches' heads at that moment. The three
   `zynthian.yml` runs (aarch64, x86_64, armv7) get these SHAs (`zynthian-ui-ref`,
   `zyncoder-ref`, `refs`), so every architecture builds the same commits. Before this change
   each run took the branch heads when it started.
2. Build, watch, check the releases (as before). The runs' URLs and nura-builds commits go to
   `runs.json`.
3. **The manifest**. The name is `ease-<UTC date>`. If that tag already exists in nura-builds,
   the run takes `-2`, `-3`, and so on. The components come from the recipes at the builds'
   nura-builds commit: all of `aports/` and `devices/`, plus the checkouts. Only components with
   packages in a published index are listed. The packages come from the three published
   `APKINDEX.tar.gz` as they are after the builds. The images come from the x86_64 run's
   `image-manifest-x86_64` artifact. The manifest is then uploaded to `ease-manifests`.
4. **Tags** (below): nura-builds itself with the `GITHUB_TOKEN`, the zynthian-ease stack's
   repositories (`TAGGED` in the script) with `EASE_TAG_TOKEN`.
5. With `EASE_REPO_TOKEN`: `releases/<name>.json` in zynthian-ease.

Steps 3 to 5 run only when the release succeeded, i.e. every architecture has the new
zynthian-ui. A failed release gets no manifest and no tags.

## Format (schema 1)

```json
{
 "schema": 1,
 "release": "ease-2026-12-13",          // null for an image build manifest
 "date": "2026-12-13T17:28:44Z",        // when the manifest was written (UTC)
 "builder": {
  "repo": "hjanetzek/nura-builds",
  "url": "https://github.com/hjanetzek/nura-builds",
  "commit": "9e89514717d824792f28b709542c9d2c1e50e5ad",   // the builds' nura-builds commit
  "run": "https://github.com/hjanetzek/nura-builds/actions/runs/...",   // the release run
  "runs": [{"arch": "x86_64", "run": "...", "commit": "9e89514717d8..."}]   // the build runs
 },
 "trigger": {"component": "zynthian-ui", "commit": "57e790baa2627155caaf5ddedaa742ded032f6cc"},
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
   "ref": "nura",                       // the branch or tag, if known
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
 "tags": [
  {"repo": "hjanetzek/zynthian-ui", "commit": "57e790baa262...", "tag": "ease-2026-12-13",
   "components": ["zynthian-ui"]},
  {"repo": "hjanetzek/amyx", "commit": "a5e4b4a43639...", "tag": "ease-2026-12-13-amyboard-usbif",
   "components": ["amyboard-usbif"]}
 ],
 "notes": ["postmarketos-ui-zynthian (x86_64): published 1-r31, the recipe has 1-r32 (its last build failed, or it is pending)"]
}
```

(The `//` comments are only here; the file is plain JSON.)

- **`from`**: `checkout` means built with `--src` from a checkout of `REPOS` (zynthian-ui,
  zyncoder, zyncoder-hw, zynthian-packages, zynthian-webconf). The commit is what the build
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
- Third-party sources are recorded but never tagged; so are our own repositories outside the
  zynthian-ease stack (`linux`, `mdt`, `teensy-audio`, `circle`, `amyx`, `amyx-bazzline`,
  `drivenbymoss-rust`, ...): `owned: true` in the manifest, but no tag.

## Tags

Every owned repository (GitHub owner `hjanetzek`) in the manifest gets the lightweight tag
`<release>` at its commit. If a repository has several commits in one release (e.g. hjanetzek/amyx
for amyboard-usbif and amyx-bazzline-lv2, hjanetzek/linux for two kernels), each commit gets
`<release>-<component>` instead. The tag step (`release-manifest.py tag`):

- creates tags only, never moves one. A tag of that name at another commit is a warning and is
  skipped; the same commit is fine (a rerun).
- tags only the manifest's `tags` list, i.e. only owned repositories.
- skips everything with a warning when its token is missing. A repository the token can't write
  to is also a warning. The run stays green; only nura-builds' own tag (`--strict`) fails the
  run.

The release name comes from nura-builds' tags (`-N` past the taken ones). It is new in
nura-builds, so in the other repositories a tag of that name can only exist if someone made it
by hand.

### Secrets

| Secret | In | What | Access |
|---|---|---|---|
| (none: `GITHUB_TOKEN`) | nura-builds | the manifest release, the tag in nura-builds | the job's `contents: write` |
| `EASE_TAG_TOKEN` | nura-builds | tags in the zynthian-ease stack's repositories | fine-grained PAT, owner hjanetzek, **Contents: read and write** on exactly these (`TAGGED` in `scripts/release-manifest.py`, the user's choice of 2026-12-13): `hjanetzek/zynthian-ui`, `hjanetzek/zyncoder`, `hjanetzek/zynthian-webconf`, `hjanetzek/zynthian-packages`, `hjanetzek/uniwidgets`, `hjanetzek/jalv`, `hjanetzek/mdt-lv2`, `hjanetzek/anton-ctrl`, `hjanetzek/fm1player-zynthian` |
| `EASE_REPO_TOKEN` | nura-builds | `releases/<name>.json` in zynthian-ease | fine-grained PAT, **Contents: read and write** on `hjanetzek/zynthian-ease` only |

A repository joins the tagged set by adding it to `TAGGED` (both copies of the script: nura-builds
and arch-builds) and to `EASE_TAG_TOKEN`'s repository list; without the token, the run warns. Repositories on Codeberg
(`owned`, but not GitHub) aren't tagged; there are none in the current manifests.

## arch-builds

arch-builds' `zynthian-release.yml` gets the same dispatch from zynthian-ui's CI (the same
`main` commit). After its build, the published check and the snapshot test, it writes a manifest
in the same format: components from `pkgs/` at the recipe commit it pushed, and packages with
Arch versions (`2610_git<time>-1`) from `arch-builds.db` of `x86_64` and `aarch64`. The release
is `ease-manifests` in hjanetzek/arch-builds, named `arch-YYYY-MM-DD[-N].json` (+ `latest.json`).
arch-builds **doesn't tag**: nura-builds tags the owned repositories, so there are no double
tags. The two manifests of one release are matched by **`trigger.commit`** (the zynthian-ui
commit). The other components can differ, because each repository pins them in its own recipes:
arch-builds' `track.yml` follows the forks' branches, while nura-builds moves its `_commit`s by
hand or by dispatch. Comparing the two manifests' commits shows where they differ. A common
release name for both is part of the release trigger in zynthian-ease (docs/release-channels.md).

## Locally

```sh
for a in aarch64 x86_64 armv7; do gh release download $a -p APKINDEX.tar.gz -O /tmp/APKINDEX-$a.tar.gz; done
scripts/release-manifest.py generate --target zynthian \
  --index aarch64=/tmp/APKINDEX-aarch64.tar.gz --index x86_64=/tmp/APKINDEX-x86_64.tar.gz \
  --index armv7=/tmp/APKINDEX-armv7.tar.gz --release ease-test -o /tmp/manifest.json
```

Without `--sources`/`--checkout`, a checkout's commit is its branch head *now*, which may be
newer than the published package. `--no-resolve` skips `git ls-remote` (tags then have no
commit). Don't run `tag` locally: it creates tags.
