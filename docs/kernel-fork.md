# Kernel branches: the fork, the local trees, the recipes, CI

How the mainline kernels of our devices are developed, published and packaged. The Xiaomi Redmi
Note 2 (hermes) is the first on this scheme; the Galaxy S III Neo (msm8226) and S5 mini
(exynos3470) still keep their series only as patches in their nura-builds overlays.

## The pieces

| What | Where |
|---|---|
| Shared git store (full clone) | `~/bastel/github/linux-msm8226-next` |
| Device worktrees of that store | `linux-mt6795` (hermes), `linux-exynos3470` (S5 mini), `linux-msm8226-q6asm` |
| Build output, per tree | `linux-<tree>-out` (`make O=...`) |
| The fork | <https://github.com/hjanetzek/linux> (remote `fork`) |
| Upstream bases | remote `stable` (kernel.org stable tree: the `vX.Y.Z` tags), `origin` (msm8226-mainline) |
| Recipe tool | `tools/kernel-fork-patches.py` (nura-builds) |
| Recipes | `overlays/<device>/device/testing/linux-postmarketos-<soc>` on the device's overlay branch |
| CI | the overlay branch's workflow (hermes: `.github/workflows/xiaomi-hermes.yml`, on `hermes*` pushes) |

The store is a **full clone**. Never re-add `--filter=blob:none` / `promisor` to its remotes: a
blobless store fetches missing blobs one batch at a time while pushing (a push took over an hour;
from the full clone 24 s). Worktrees share the store: no `git gc`/`repack`/`fetch --refetch` while
another session works in a worktree without telling it.

## Branches in the fork

| Branch | Contents |
|---|---|
| `upstream-<version>` | exactly the upstream tag (`upstream-7.3.6` = `v7.3.6`), the base of the device branches |
| `linux-<device>-<version>` | the device's series on `upstream-<version>`, one commit per change, no merges |
| `master` | the fork's default, from torvalds; left alone |

Every device branch has a **draft PR** against its `upstream-<version>`: the reading view of the
series (commits, files, the diff). Never merged. Its description says what works and how the
branch is packaged. hermes: <https://github.com/hjanetzek/linux/pull/1>.

A new kernel release is a **new branch** (`linux-xiaomi-hermes-7.3.7` or `-7.4.2`) with a new
draft PR; the old branch and PR stay (old recipes name their commits in `_fork_commit`). On a
device branch, push **fast-forward only**: every commit a recipe was built from must stay
reachable. A cleanup that rewrites history (squash, reorder) goes into the next release's branch.

## Development: locally

During bring-up, work on a local branch in the device's worktree (any name, e.g.
`mt6795-hermes-smp`), build and flash locally (hermes: `tools/hermes-mainline.sh` in
nura-builds-hermes). Nothing is pushed. Push to the fork only:
- a state that works and should be packaged, and
- the rebase onto a new kernel release.

## Publishing a stable state (same release)

```sh
cd ~/bastel/github/linux-mt6795
git push fork mt6795-hermes-smp:refs/heads/linux-xiaomi-hermes-7.3.6   # fast-forward

cd ~/bastel/github/nura-builds-hermes
tools/kernel-fork-patches.py overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795 \
    linux-xiaomi-hermes-7.3.6 --ref mt6795-hermes-smp --tree ~/bastel/github/linux-mt6795
# pkgrel + 1 in the APKBUILD, then:
git add -A overlays/hermes/device/testing/linux-postmarketos-mediatek-mt6795
git commit -m "linux-postmarketos-mediatek-mt6795 7.3.6-rN: fork linux-xiaomi-hermes-7.3.6 <sha12>"
git push origin hermes                                                   # starts CI
```

The tool refuses a tip that isn't on the fork (`--local` only for a test build of an unpushed
branch, never for a commit you push). It rewrites the numbered patches (`git format-patch
--zero-commit --no-numbered`: only new or changed commits show up in the diff), the `.patch`
lines of `source=`, `sha512sums`, `_fork_branch` and `_fork_commit`.

Then check the CI run, not just its colour: the artifact (hermes: `new-hermes-aarch64`) has to
contain the kernel package with the new pkgrel. Flash from it to test (hermes: `/boot/vmlinuz`
of the package is the boot image's kernel: shim + Image, gzipped, DTB appended).

Update the draft PR's description when the "what works" list changes (`gh pr edit N -R
hjanetzek/linux --body-file ...`); the commit list updates itself.

## A new kernel release

```sh
cd ~/bastel/github/linux-msm8226-next
git fetch stable tag v7.3.7                       # or the new series' tag
git push fork 'v7.3.7^{commit}:refs/heads/upstream-7.3.7'

cd ~/bastel/github/linux-mt6795
git checkout -b mt6795-hermes-7.3.7 mt6795-hermes-smp
git rebase --onto v7.3.7 v7.3.6                   # resolve, build, flash, test locally
git push fork mt6795-hermes-7.3.7:refs/heads/linux-xiaomi-hermes-7.3.7
gh pr create -R hjanetzek/linux --draft --base upstream-7.3.7 --head linux-xiaomi-hermes-7.3.7 \
    --title "Xiaomi Redmi Note 2 (hermes) on v7.3.7: bring-up series" --body-file ...
```

The first push of a new release also sends the stable commits since the last tag the fork has
(it has torvalds' `vX.Y`, not the stable `vX.Y.Z`); from the full clone that takes seconds.

In the recipe: `pkgver=7.3.7`, `pkgrel=0`, then the tool with `linux-xiaomi-hermes-7.3.7` (and
`--ref mt6795-hermes-7.3.7`). It downloads the new kernel.org tarball once to compute its sha512
(or `--sums-from` another recipe that has the same tarball). The config: after `make olddefconfig`
on the new tree, copy the result into the recipe's `config-*.aarch64` if new options matter.

## Adding a device

1. Its series as a local branch on an upstream tag in a worktree of the store.
2. `upstream-<version>` in the fork if missing; push `linux-<device>-<version>`; draft PR.
3. A recipe in the device's overlay (copy hermes' APKBUILD: tarball, `$_config`, `_fork_branch`,
   `_fork_commit`, the device's build/package steps), then the tool.
4. A target file and workflow for the overlay branch (`targets/hermes.sh`,
   `xiaomi-hermes.yml`: build-target.yml), a row in the table below.

## Devices

| Device | Fork branch (PR) | Local branch, worktree | Recipe | Overlay branch, CI |
|---|---|---|---|---|
| Xiaomi Redmi Note 2 (hermes) | `linux-xiaomi-hermes-7.3.6` ([#1](https://github.com/hjanetzek/linux/pull/1)) | `mt6795-hermes-smp`, `linux-mt6795` | `linux-postmarketos-mediatek-mt6795` | `hermes`, `xiaomi-hermes.yml` |
| Galaxy S III Neo (s3ve3g) | not yet (patches in `overlays/s3ve3g`) | `linux-msm8226-next` | `linux-postmarketos-qcom-msm8226` | `main`, `galaxy-s3-neo.yml` |
| Galaxy S5 mini (kminilte) | not yet (patches in `overlays/kminilte`) | `exynos3470`, `linux-exynos3470` | `linux-postmarketos-exynos3470` | `main` (no CI yet) |

## Planned: CI in the fork

A `nura-ci` strand (an orphan branch with only `.github/` and build scripts) merged into
`build/<device branch>` branches, whose pushes build the kernel on GitHub's arm64 runners (flashable
artifacts) and then dispatch nura-builds to run the tool, commit the recipe and build the
packages. Not built yet.
