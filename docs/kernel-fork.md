# Kernel branches: the fork, the local trees, the recipes, CI

How the mainline kernels of our devices are developed, published and packaged. The Xiaomi Redmi
Note 2 (hermes) was the first on this scheme, then the S5 mini (exynos3470) and the Galaxy S III Neo
(msm8226).

## The pieces

| What | Where |
|---|---|
| Shared git store (full clone) | `~/bastel/github/linux-msm8226-next` |
| Device worktrees of that store | `linux-mt6795` (hermes), `linux-exynos3470` (S5 mini), `linux-s3ve3g` (S III Neo), `linux-msm8226-q6asm` |
| Build output, per tree | `linux-<tree>-out` (`make O=...`) |
| The fork | <https://github.com/hjanetzek/linux> (remote `fork`) |
| Upstream bases | remote `stable` (kernel.org stable tree: the `vX.Y.Z` tags), `origin` (msm8226-mainline) |
| Recipe tool, push helper | `tools/kernel-fork-patches.py`, `tools/kernel-fork-push.sh` (nura-builds) |
| The fork's CI strand | branch `nura-ci` (local repo `~/bastel/github/linux-nura-ci`): `kernel.yml`, `nura-ci/devices/*.conf` |
| Recipe updates from the fork | `.github/workflows/kernel-fork.yml` (nura-builds main, repository_dispatch) |
| Recipes | `overlays/<device>/device/testing/linux-postmarketos-<soc>` (main) |
| CI | the device's workflow (hermes: `.github/workflows/xiaomi-hermes.yml`), started by kernel-fork.yml on main or by pushes to its branch (`hermes*`) |

The store is a **full clone**. Never re-add `--filter=blob:none` / `promisor` to its remotes: a
blobless store fetches missing blobs one batch at a time while pushing (a push took over an hour;
from the full clone 24 s). Worktrees share the store: no `git gc`/`repack`/`fetch --refetch` while
another session works in a worktree without telling it.

## Branches in the fork

| Branch | Contents |
|---|---|
| `upstream-<version>` | exactly the upstream tag (`upstream-7.3.6` = `v7.3.6`), the base of the device branches |
| `linux-<device>-<version>` | the device's series on `upstream-<version>`, one commit per change, no merges |
| `nura-ci` | orphan: the fork's CI only (never merged into a device branch) |
| `build/linux-<device>-<version>` | the device branch merged with `nura-ci`, force-pushed by `kernel-fork-push.sh`; its pushes run the CI |
| `master` | the fork's default, from torvalds; left alone |

Every device branch has a **draft PR** against its `upstream-<version>`: the reading view of the
series (commits, files, the diff). Never merged. Its description says what works and how the
branch is packaged. hermes: <https://github.com/hjanetzek/linux/pull/1>.

A new kernel release is a **new branch** (`linux-xiaomi-hermes-7.3.7` or `-7.4.2`) with a new
draft PR; the old branch and PR stay. On a device branch, prefer **fast-forward** pushes. Rewriting
its history (squash, reorder, reword) is allowed when needed (`kernel-fork-push.sh --force`): the
recipes keep their patches, and every packaged series stays as an asset of the release
`series/<branch>`; only an old recipe's `_fork_commit` may then name a commit no branch has.

## Development: locally

During bring-up, work on a local branch in the device's worktree (any name, e.g.
`mt6795-hermes-smp`), build and flash locally (hermes: `tools/hermes-mainline.sh` in
nura-builds-hermes). Nothing is pushed. Push to the fork only:
- a state that works and should be packaged, and
- the rebase onto a new kernel release.

## Publishing a stable state (same release)

```sh
tools/kernel-fork-push.sh linux-xiaomi-hermes-7.3.6 mt6795-hermes-smp
```

It pushes the local branch to the fork's device branch (a fast-forward; `--force` for a rewrite),
then force-pushes `build/linux-xiaomi-hermes-7.3.6` = that commit merged with the fork's `nura-ci`
strand (made from objects: no worktree is touched). That push starts the fork's CI
(`kernel.yml`, <https://github.com/hjanetzek/linux/actions>):

1. **series**: `git format-patch` of the device branch (`--zero-commit --no-numbered
   --no-signature`), published as `<branch>-<sha12>.tar.gz` in the fork's release
   `series/<branch>` (public);
2. **build**: the kernel with the in-tree defconfig on an arm64 runner (clang, ccache); artifact
   `kernel-<device>-<sha>`: Image, DTB, the boot image's `vmlinuz`, `.config`, System.map;
3. **package**: dispatches nura-builds' `kernel-fork.yml` with the series' URL and watches it.

nura-builds' `kernel-fork.yml` puts the series into the recipe (`tools/kernel-fork-patches.py
--patches --bump`: pkgver from the branch name, pkgrel +1 for a new commit, 0 for a new release),
commits it to the overlay branch as `github-actions[bot]`, starts that branch's workflow, waits for
it and fails unless the new kernel package is in its artifact. Pull the overlay branch before your
next local change to the recipe.

What each device needs is in the strand: `nura-ci/devices/<device>.conf` (defconfig, DTB, the
boot-image step, and the nura-builds recipe, overlay branch, workflow and artifact). The fork
needs the secret `NURA_DISPATCH_TOKEN` (fine-grained token, hjanetzek/nura-builds: Contents
read/write, Actions read); without it the fork's CI builds but doesn't package.

By hand (no fork CI, or a test build of an unpushed branch with `--local`):

```sh
cd ~/bastel/github/nura-builds-hermes
tools/kernel-fork-patches.py overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795 \
    linux-xiaomi-hermes-7.3.6 --ref mt6795-hermes-smp --tree ~/bastel/github/linux-mt6795 --bump
git add -A overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795
git commit -m "linux-postmarketos-mediatek-mt6795 7.3.6-rN: fork linux-xiaomi-hermes-7.3.6 <sha12>"
git push origin hermes                                                   # starts CI
```

The tool refuses a tip that isn't on the fork. It rewrites the numbered patches (only new or
changed commits show up in the diff), the `.patch` lines of `source=`, `sha512sums`,
`_fork_branch` and `_fork_commit`; `--bump` sets pkgrel (and exits 3 when the recipe is at that
commit already).

Then check the artifact (hermes: `new-hermes-aarch64`) for the kernel package with the new pkgrel,
and flash from it to test (hermes: the package's `/boot/vmlinuz` is the boot image's kernel: shim +
Image, gzipped, DTB appended).

Update the draft PR's description when the "what works" list changes (`gh pr edit N -R
hjanetzek/linux --body-file ...`); the commit list updates itself.

## Channels (edge and v26.12)

The aports kernels (the `kernels` set: Raspberry Pi 4, ODROID N2, the Duet) build on both channels
(docs/ci-plan.md "Channels: edge and v26.12", phase 2): the same recipe and version, one package per
channel's release (`aarch64` and `v26.12/aarch64`). kernel-fork.yml's `sets.yml` run builds edge and
starts v26.12's (the `NURA_CHANNELS` fan-out); it fails on edge's release and only warns when
v26.12's lacks the package after 2 hours. The Duet's v26.12 device package wants the kernel's old
name: `overlays/nura-v26.12/.../linux-postmarketos-mediatek-mt81` (an empty package depending on
linux-nura-mediatek-mt81) covers it, so the recipe stays one. The phones' overlay builds are edge's
(their workflows have a `channel` input for test builds). The fork's `nura-ci/devices/*.conf` need
nothing for this.

## Series mode (big series)

A recipe with a `_fork_series=` line doesn't carry the patches: `kernel-fork-patches.py` puts the
fork's release asset (`series/<branch>/<branch>-<sha12>.tar.gz`) into `source=` with its sha512
and sets `_fork_series` to its URL; the recipe's `prepare()` applies `$srcdir/patches/*.patch`.
For series that would bloat this repository: the Raspberry Pi 4 (`linux-rpi-rt`, Alpine's rpi
patch, 8.7 MB). The fork's CI makes the asset reproducibly and never replaces it, so the checksum
holds.

## A new kernel release

The fork's CI strand checks this weekly: `rebase-check.yml` (hjanetzek/linux, branch `nura-ci`,
`nura-ci/README.md`) rebases each device branch onto the newest stable of its series and the next
mainline release, builds it if the rebase is clean, and comments the result on the device's draft PR.
The actual move to a new release is done by hand:

```sh
cd ~/bastel/github/linux-msm8226-next
git fetch stable tag v7.3.7                       # or the new series' tag
git push fork 'v7.3.7^{commit}:refs/heads/upstream-7.3.7'

cd ~/bastel/github/linux-mt6795
git checkout -b mt6795-hermes-7.3.7 mt6795-hermes-smp
git rebase --onto v7.3.7 v7.3.6                   # resolve, build, flash, test locally
~/bastel/github/nura-builds/tools/kernel-fork-push.sh linux-xiaomi-hermes-7.3.7 mt6795-hermes-7.3.7
gh pr create -R hjanetzek/linux --draft --base upstream-7.3.7 --head linux-xiaomi-hermes-7.3.7 \
    --title "Xiaomi Redmi Note 2 (hermes) on v7.3.7: bring-up series" --body-file ...
```

The first push of a new release also sends the stable commits since the last tag the fork has
(it has torvalds' `vX.Y`, not the stable `vX.Y.Z`); from the full clone that takes seconds.

The fork's CI packages it like any push: pkgver from the branch name (7.3.7), pkgrel 0; the tool
downloads the new kernel.org tarball once for its sha512. The defconfig is part of the series: if
new options matter, `make savedefconfig` on the new tree and commit it on the branch.

## Adding a device

1. Its series as a local branch on an upstream tag in a worktree of the store.
2. `upstream-<version>` in the fork if missing; push `linux-<device>-<version>`; draft PR.
3. Its defconfig as a commit on the branch (`arch/<arch>/configs/<device>_defconfig`).
4. A recipe in the device's overlay (copy hermes' APKBUILD: tarball, `_defconfig`, `_fork_branch`,
   `_fork_commit`, the device's build/package steps), then the tool.
5. `nura-ci/devices/<device>.conf` (+ a boot-image step if needed) on the fork's `nura-ci` strand
   (`~/bastel/github/linux-nura-ci`, pushed to the fork's `nura-ci`).
6. A target file and workflow for the overlay branch (`targets/hermes.sh`,
   `xiaomi-hermes.yml`: build-target.yml), a row in the table below.

## Devices

| Device | Fork branch (PR) | Local branch, worktree | Recipe | Overlay branch, CI |
|---|---|---|---|---|
| Xiaomi Redmi Note 2 (hermes) | `linux-xiaomi-hermes-7.4` ([#7](https://github.com/hjanetzek/linux/pull/7); 7.3.6: [#1](https://github.com/hjanetzek/linux/pull/1)) | `mt6795-hermes-7.4`, `linux-mt6795` | `linux-postmarketos-mediatek-mt6795` (series mode) | `main`, `xiaomi-hermes.yml` |
| Galaxy S III Neo (s3ve3g) | `linux-samsung-s3ve3g-7.3.6` ([#3](https://github.com/hjanetzek/linux/pull/3)) | `s3ve3g-7.3.6`, `linux-s3ve3g` | `linux-postmarketos-qcom-msm8226` | `main`, `galaxy-s3-neo.yml` (started by kernel-fork.yml) |
| Galaxy S5 mini (kminilte) | `linux-samsung-kminilte-7.3.6` ([#2](https://github.com/hjanetzek/linux/pull/2)) | `exynos3470`, `linux-exynos3470` | `linux-postmarketos-exynos3470` | `main`, `samsung-kminilte.yml` (started by kernel-fork.yml) |
| ODROID N2/N2+ (RT) | `linux-hardkernel-odroid-n2-7.2.14` ([#4](https://github.com/hjanetzek/linux/pull/4)) | `odroid-n2-7.2.14`, `linux-odroid-n2` | `aports/kernel/linux-postmarketos-amlogic-rt` | `main`, `sets.yml` (set kernels, published to aarch64) |
| Lenovo Duet, MediaTek Chromebooks (google-kukui) | `linux-google-kukui-7.3.7` ([#6](https://github.com/hjanetzek/linux/pull/6)) | `kukui-7.3.7`, `linux-kukui` | `overlays/nura/device/community/linux-nura-mediatek-mt81` (replaces Nura's recipe of that name: target zynthian's `OVERLAY`; pkgrel from 100) | `main`, `sets.yml` (set kernels, published to aarch64) |
| Google Pixel 3 (google-blueline, Arch only) | `linux-google-blueline-7.3.7` ([#9](https://github.com/hjanetzek/linux/pull/9)) on `upstream-sdm845-7.3.7` (sdm845-mainline's tag, set in the device conf) | `blueline-7.3.7-nosocprop`, `linux-blueline` | arch-builds `pkgs/devices/linux-google-blueline` (no Nura recipe: Nura keeps pmOS' linux-nura-qcom-sdm845) | arch-builds |
| Raspberry Pi 4 (RT) | `linux-raspberrypi-rpi4-6.18.64` ([#5](https://github.com/hjanetzek/linux/pull/5)) | `rpi4-6.18.64`, `linux-rpi4` | `aports/kernel/linux-rpi-rt` (series mode) | `main`, `sets.yml` (set kernels, published to aarch64) |
