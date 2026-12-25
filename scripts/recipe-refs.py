#!/usr/bin/env python3
"""Move recipes to branches, tags or commits for a test build (packages.yml's recipe-refs input),
in this checkout only: scripts/recipe-move.py without --commit, with a short form.

  recipe-refs.py [--target T] [--github-output FILE] WORD...

WORD: NAME=REF (REF a branch, tag or commit, also abbreviated: the repository is the one the
recipe builds from, its first GitHub source, e.g. anton-ctrl=359534d clapjack=main) or
NAME=OWNER/REPO@REF (recipe-move.py's own form, e.g. for a fork). NAME is the recipe's pkgname.
A checkout of the target (targets/<T>.sh REPOS: zynthian-ui, zyncoder, ...) isn't a recipe: those
take their ref from packages.yml's zynthian-ui-ref / zyncoder-ref inputs (or <NAME>_REF), and fail
here.

recipe-move.py's rules apply: the new commit must be newer than the recipe's (GitHub's compare
"ahead"; "diverged", e.g. a branch that doesn't contain the recipe's commit, with a warning when
its version comes out higher); an older one fails (versions only go up: apk would see the test
package as older than the installed one). A ref at the recipe's commit leaves the recipe as it is
(the package is still built). Prints the names to build, space separated, on stdout (and
names=... into --github-output); recipe-move.py's lines on stderr.
"""
import argparse, importlib.util, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
_spec = importlib.util.spec_from_file_location("release_manifest", os.path.join(HERE, "release-manifest.py"))
assert _spec and _spec.loader
rm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rm)

NAME = r"[a-z0-9][a-z0-9._+-]*"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--target", help="targets/<target>.sh: its checkouts aren't recipes")
    p.add_argument("--github-output", metavar="FILE", help="append names=<names> to FILE")
    p.add_argument("words", nargs="*", metavar="NAME=REF|NAME=OWNER/REPO@REF")
    a = p.parse_args()
    checkouts = {n for n, *_ in rm.read_target(a.target)[0]} if a.target else set()
    recipes = None
    moves, names, problems = [], [], []
    for w in a.words:
        m = re.fullmatch(rf"({NAME})=(\S+)", w)
        if not m:
            problems.append(f"{w}: not NAME=REF or NAME=OWNER/REPO@REF")
            continue
        name, spec = m.groups()
        if name in checkouts:
            problems.append(f"{name} is a checkout of the target {a.target}, not a recipe: packages.yml's "
                            "zynthian-ui-ref and zyncoder-ref inputs set the checkouts' refs")
            continue
        if re.fullmatch(r"[\w.-]+/[\w.-]+@\S+", spec):
            moves.append(w)
        else:
            if recipes is None:
                recipes = {r["name"]: r for r in rm.read_recipes(["aports", "devices"])}
            r = recipes.get(name)
            if not r:
                problems.append(f"{name}: no recipe of that name in aports/ or devices/")
                continue
            slug = next((rm.github_slug(rm.repo_url(u)) for u, _ in rm.component_sources(r)
                         if rm.github_slug(rm.repo_url(u))), None) or rm.github_slug(r["url"].rstrip("/"))
            if not slug:
                problems.append(f"{name}: {r['path']} builds from no GitHub repository: "
                                "give NAME=OWNER/REPO@REF")
                continue
            moves.append(f"{name}={slug}@{spec}")
        if name not in names:
            names.append(name)
    for x in problems:
        print(f"::error::recipe-refs: {x}", file=sys.stderr)
    if problems:
        sys.exit(1)
    if moves:
        cmd = [sys.executable, os.path.join(HERE, "recipe-move.py")]
        if a.target:
            cmd += ["--target", a.target]
        print("recipe-refs: " + " ".join(cmd[1:] + moves), file=sys.stderr)
        # recipe-move.py's table (moved recipes) to stderr: stdout is the list of names
        if subprocess.run(cmd + moves, cwd=ROOT, stdout=sys.stderr).returncode:
            sys.exit(1)
    print(" ".join(names))
    if a.github_output:
        with open(a.github_output, "a") as f:
            f.write(f"names={' '.join(names)}\n")


if __name__ == "__main__":
    main()
