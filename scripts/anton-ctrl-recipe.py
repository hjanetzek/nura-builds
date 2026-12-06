#!/usr/bin/env python3
"""Anton's recipe for a ref of github.com/hjanetzek/anton-ctrl (anton-ctrl-testing.yml,
anton-ctrl-release.yml).

Rewrites aports/engines/anton-ctrl/APKBUILD in place:
- _commit: the ref's commit (GitHub's archive of it is the source; the firmware is in-tree, the
  cli/ submodule is only for the tests)
- depends, makedepends, subpackages, build() and package(): from anton-ctrl's own
  packaging/alpine/APKBUILD at that commit
- pkgver: its pkgver with the _git date replaced by the commit's time (_gitYYYYMMDDhhmmss), pkgrel
  0: every commit its own, increasing version (anton-ctrl's main publishes every push)
- sha512sums: of the downloaded archive

With --release: only when the commit's time is later than the recipe's version (the same or an
older commit: nothing to do, newer=0).

Usage: anton-ctrl-recipe.py [--release] REF [RECIPE]   (gh with a token; prints KEY=VALUE lines
for $GITHUB_OUTPUT: sha, version, newer)
"""
import importlib.util, os, re, sys

# the helpers of mdt-recipe.py (gh, raw, sha512_url, var, func)
_spec = importlib.util.spec_from_file_location(
    "mdt_recipe", os.path.join(os.path.dirname(os.path.abspath(__file__)), "mdt-recipe.py"))
assert _spec and _spec.loader
m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(m)

REPO = "hjanetzek/anton-ctrl"


def main():
    args = [a for a in sys.argv[1:] if a != "--release"]
    release = "--release" in sys.argv[1:]
    ref = args[0]
    recipe = args[1] if len(args) > 1 else "aports/engines/anton-ctrl/APKBUILD"
    c = m.gh(f"repos/{REPO}/commits/{ref}")
    sha = c["sha"]
    stamp = re.sub(r"\D", "", c["commit"]["committer"]["date"])[:14]  # YYYYMMDDhhmmss
    up = m.raw(REPO, sha, "packaging/alpine/APKBUILD")
    pkgver = m.var(up, "pkgver")
    if not pkgver:
        sys.exit("no pkgver in anton-ctrl's APKBUILD")
    version = re.sub(r"_git\d+", "", pkgver) + f"_git{stamp}"

    s = open(recipe).read()
    cur = m.var(s, "pkgver") or ""
    newer = m.vkey(version, "0") > m.vkey(cur, m.var(s, "pkgrel") or "0")
    print(f"sha={sha}")
    print(f"version={version}-r0")
    print(f"current={cur}-r{m.var(s, 'pkgrel') or '0'}")
    print(f"newer={int(newer)}")
    if release and not newer:
        return

    s = re.sub(r"^pkgver=.*$", f"pkgver={version}", s, count=1, flags=re.M)
    s = re.sub(r"^pkgrel=.*$", "pkgrel=0", s, count=1, flags=re.M)
    s, n = re.subn(r"^_commit=.*$", f"_commit={sha}", s, count=1, flags=re.M)
    assert n == 1, "_commit"
    for name in ("depends", "makedepends", "subpackages"):
        v = m.var(up, name)
        if v is not None:
            s, n = re.subn(rf'^{name}=".*?"', f'{name}="{v}"', s, count=1, flags=re.M | re.S)
            assert n == 1, name
    for name in ("build", "package"):
        s = s.replace(m.func(s, name), m.func(up, name), 1)
    sha512 = m.sha512_url(f"https://github.com/{REPO}/archive/{sha}.tar.gz")
    s, n = re.subn(r'^sha512sums="\n.*?\n"', f'sha512sums="\n{sha512}  anton-ctrl-{sha}.tar.gz\n"',
                   s, count=1, flags=re.M | re.S)
    assert n == 1, "sha512sums"
    open(recipe, "w").write(s)


if __name__ == "__main__":
    main()
