#!/bin/sh
# kernel-fork-push.sh [--force] FORK_BRANCH [LOCAL_REF]: publish a device branch to the kernel fork
# and start its CI (docs/kernel-fork.md).
# - pushes LOCAL_REF (default FORK_BRANCH) to the fork's FORK_BRANCH: fast-forward, or with --force
#   a rewritten history (allowed when needed; the recipes keep their patches either way, only their
#   _fork_commit may then point to a commit no branch has)
# - makes build/FORK_BRANCH = a merge of it with the fork's nura-ci strand (written as objects with
#   merge-tree/commit-tree: no worktree is touched) and force-pushes it: the fork's kernel.yml
#   builds the kernel, then dispatches nura-builds to update the recipe and build the packages
# Run anywhere; works on the shared kernel store (KERNEL_STORE, default
# ~/bastel/github/linux-msm8226-next) with its remote "fork".
set -eu
force=
[ "${1:-}" = --force ] && { force=-f; shift; }
branch=${1:?usage: $0 [--force] FORK_BRANCH [LOCAL_REF]}
ref=${2:-$branch}
store=${KERNEL_STORE:-$HOME/bastel/github/linux-msm8226-next}
g() { git -C "$store" "$@"; }

tip=$(g rev-parse --verify "$ref^{commit}")
g fetch -q fork nura-ci "refs/heads/$branch" 2>/dev/null || g fetch -q fork nura-ci
strand=$(g rev-parse --verify fork/nura-ci 2>/dev/null || g rev-parse FETCH_HEAD)
if [ -z "$force" ] && old=$(g rev-parse -q --verify "refs/remotes/fork/$branch"); then
	g merge-base --is-ancestor "$old" "$tip" ||
		{ echo "$ref ($tip) isn't a fast-forward of fork/$branch ($old): --force to rewrite it" >&2; exit 1; }
fi
g push -q $force fork "$tip:refs/heads/$branch"
echo "fork $branch -> ${tip%"${tip#????????????}"}"

tree=$(g merge-tree --write-tree --allow-unrelated-histories "$tip" "$strand") || {
	echo "build/$branch: the device branch and the nura-ci strand conflict (the strand's files must" >&2
	echo "not exist in the kernel tree: .github/ and nura-ci/ only):" >&2
	printf '%s\n' "$tree" | sed 1d >&2
	exit 1
}
merge=$(g commit-tree "$tree" -p "$tip" -p "$strand" -m "build $branch: $tip + nura-ci")
g push -q -f fork "$merge:refs/heads/build/$branch"
echo "fork build/$branch -> ${merge%"${merge#????????????}"}: https://github.com/hjanetzek/linux/actions"
