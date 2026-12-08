---
name: kernel-fork
description: Work with our mainline kernel branches - the shared git store and device worktrees (~/bastel/github/linux-*), the fork github.com/hjanetzek/linux (upstream-<version> and linux-<device>-<version> branches, draft PRs), tools/kernel-fork-patches.py and the kernel recipes and CI in nura-builds. Use before pushing a kernel branch, updating a kernel recipe's patches, rebasing onto a new kernel release, adding a device to the fork, or doing git maintenance in the kernel store.
---

# Kernel branches

The full protocol is `docs/kernel-fork.md` in nura-builds (main). Read it before acting; the short
version:

- **Store:** `~/bastel/github/linux-msm8226-next` is a full clone shared by the device worktrees
  (`linux-mt6795`, `linux-exynos3470`, `linux-msm8226-q6asm`). Never make it blobless again. No
  `gc`/`repack`/`refetch` while another session works in a worktree: tell it first.
- **Fork** (remote `fork`): `upstream-<version>` = the upstream tag; `linux-<device>-<version>` =
  the device's series on it, fast-forward pushes preferred (rewrites allowed when needed:
  `kernel-fork-push.sh --force`); one draft PR per device branch against its
  base (a reading view, never merged). A new kernel release = a new branch and a new draft PR.
- **When to push:** during bring-up nothing; work and build locally. Push a state that works and
  should be packaged, and the rebase onto a new release.
- **Publishing:** `tools/kernel-fork-push.sh <fork branch> <local branch>` (nura-builds): pushes
  the device branch and `build/<branch>` (merged with the fork's `nura-ci` strand); the fork's CI
  makes the patch series, builds the kernel and dispatches nura-builds' `kernel-fork.yml`, which
  commits the recipe to the overlay branch and builds the packages. By hand instead:
  `tools/kernel-fork-patches.py <recipe dir> <fork branch> --ref <local branch> --tree <worktree>
  --bump`, commit, push. Either way: check the artifact for the new package, not just a green run.
- **Devices** and their branches, recipes and workflows: the table in `docs/kernel-fork.md`; add a
  row when a device moves to the fork.
