#!/usr/bin/env python3
"""Refresh a kernel recipe's patch series from a branch of the kernel fork.

The kernel trees live in the fork github.com/hjanetzek/linux, one branch per device and kernel
release, named after it (linux-xiaomi-hermes-7.3.6: the Redmi Note 2 on v7.3.6; a rebase is a new
branch). The recipes keep building from kernel.org's tarball (cached, shared by all devices) plus
the branch's commits as numbered patches, so a kernel update is: push the branch to the fork, run
this, commit the recipe.

What it does to RECIPE_DIR/APKBUILD:
- removes the old NNNN-*.patch files of the recipe and writes `git format-patch BASE..BRANCH`
  (zero commit ids, no signature, "[PATCH]" without n/m: the same commits give the same files,
  and a new commit doesn't touch the others)
- replaces the .patch lines of source= with the new series (other sources stay where they are)
- sets _fork_branch= and _fork_commit= (the branch's tip: which tree the package was built from)
- recomputes sha512sums: local files hashed here; downloads (the kernel tarball) keep the sum
  already in the recipe, or take it from another recipe with the same file (--sums-from), or
  download it once and hash it (a new kernel release: kernel.org's tarball, ~150 MB)

The tip must be on the fork (git ls-remote), so every packaged tree can be found again; --local
skips that check for a test build of an unpushed branch.

Usage: kernel-fork-patches.py RECIPE_DIR BRANCH [--ref LOCAL_REF] [--base v7.3.6]
           [--tree ~/src/linux] [--fork https://github.com/hjanetzek/linux] [--local]
           [--sums-from OTHER/APKBUILD]
       kernel-fork-patches.py --name RECIPE_DIR      (prints "<pkgname> <pkgver>-r<pkgrel>")
BRANCH is the fork's branch; --ref the same commits in TREE under another name (default BRANCH);
BASE defaults to the recipe's pkgver as a tag (v<pkgver>); TREE to the current directory.
"""
import argparse, hashlib, os, re, shutil, subprocess, sys, urllib.request

FORK = "https://github.com/hjanetzek/linux"


def git(tree, *args):
    return subprocess.run(["git", "-C", tree, *args], check=True, capture_output=True,
                          text=True).stdout.strip()


def sha512(path):
    h = hashlib.sha512()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def field(s, pattern, what):
    m = re.search(pattern, s, re.M)
    if not m:
        sys.exit(f"no {what} in the recipe")
    return m.group(1)


def shell_vars(s):
    """$var, ${var} and ${var%%.*} expanded from the APKBUILD's one-line assignments
    (pkgname=linux-$_flavor, _config="config-$_flavor.$arch", ...), as far as they are simple"""
    vals = {}
    # name="value" (also over several lines: _config="a b c" as a list), name=value
    for m in re.finditer(r'^(\w+)="(.*?)"', s, re.M | re.S):
        vals.setdefault(m.group(1), " ".join(m.group(2).split()))
    for m in re.finditer(r'^(\w+)=([^"\s]\S*)\s*$', s, re.M):
        vals.setdefault(m.group(1), m.group(2))

    def expand(t, depth=0):
        def one(m):
            name, op = m.group(1) or m.group(3), m.group(2)
            v = vals.get(name)
            if v is None:
                return m.group(0)
            v = expand(v, depth + 1) if depth < 5 else v
            if op == "%%.*":
                v = v.split(".")[0]
            return v
        return re.sub(r"\$\{(\w+)(%%\.\*)?\}|\$(\w+)", one, t)
    return expand


def block(s, name):
    """the "..." block of a shell variable: (start, end, content)"""
    m = re.search(rf'^{name}="(.*?)"', s, re.M | re.S)
    if not m:
        sys.exit(f"no {name}= in the recipe")
    return m.start(1), m.end(1), m.group(1)


def main():
    if sys.argv[1:2] == ["--name"]:
        # kernel-fork-patches.py --name RECIPE_DIR: "<pkgname> <pkgver>-r<pkgrel>", expanded
        e = shell_vars(open(os.path.join(sys.argv[2], "APKBUILD")).read())
        print(e("$pkgname"), e("$pkgver") + "-r" + e("$pkgrel"))
        return
    ap = argparse.ArgumentParser()
    ap.add_argument("recipe")
    ap.add_argument("branch")
    ap.add_argument("--ref")
    ap.add_argument("--base")
    ap.add_argument("--tree", default=".")
    ap.add_argument("--fork", default=FORK)
    ap.add_argument("--local", action="store_true")
    ap.add_argument("--sums-from")
    ap.add_argument("--patches", help="a series made elsewhere (the fork's CI): its *.patch files")
    ap.add_argument("--commit", help="with --patches: the commit the series ends at")
    ap.add_argument("--series-url", help="series mode: the fork's release asset (default: derived)")
    ap.add_argument("--pkgver", help="set pkgver (the base release of the branch)")
    ap.add_argument("--bump", action="store_true",
                    help="pkgrel: 0 for a new pkgver, +1 for a new commit; nothing to do: exit 3")
    a = ap.parse_args()

    apkbuild = os.path.join(a.recipe, "APKBUILD")
    s = open(apkbuild).read()
    oldver = field(s, r"^pkgver=(\S+)", "pkgver=")
    oldcommit = (re.search(r"^_fork_commit=(\S+)", s, re.M) or [None, ""])[1]
    pkgver = a.pkgver or oldver
    if a.patches:
        if not a.commit:
            sys.exit("--patches needs --commit")
        tip = a.commit
    else:
        base = a.base or f"v{pkgver}"
        tip = git(a.tree, "rev-parse", f"{a.ref or a.branch}^{{commit}}")
        git(a.tree, "merge-base", "--is-ancestor", base, tip)  # fails if BRANCH isn't on BASE
    if a.bump:
        if pkgver != oldver:
            rel = "0"
        elif tip != oldcommit:
            rel = str(int(field(s, r"^pkgrel=(\d+)", "pkgrel=")) + 1)
        else:
            print(f"{apkbuild}: already at {tip[:12]}")
            sys.exit(3)
        s = re.sub(r"^pkgrel=.*$", f"pkgrel={rel}", s, count=1, flags=re.M)
    s = re.sub(r"^pkgver=.*$", f"pkgver={pkgver}", s, count=1, flags=re.M)

    if not a.local:
        remote = subprocess.run(["git", "ls-remote", a.fork, f"refs/heads/{a.branch}"],
                                check=True, capture_output=True, text=True).stdout.split()
        if not remote:
            sys.exit(f"{a.branch} isn't on {a.fork} (push it, or --local for a test build)")
        if remote[0] != tip:
            sys.exit(f"{a.fork} {a.branch} is at {remote[0][:12]}, the tree at {tip[:12]}: "
                     "push (or fetch) first")

    for f in os.listdir(a.recipe):
        if re.match(r"^\d{4}-.*\.patch$", f):
            os.remove(os.path.join(a.recipe, f))
    if re.search(r"^_fork_series=", s, re.M):
        # series mode (big series, e.g. the Raspberry Pi tree): the recipe doesn't carry the patches
        # but the fork's release asset with them (its prepare() applies $srcdir/patches/*.patch)
        url = a.series_url or f"{a.fork}/releases/download/series/{a.branch}/{a.branch}-{tip[:12]}.tar.gz"
        name = url.rsplit("/", 1)[1]
        s = re.sub(r'^_fork_series=.*$', f'_fork_series="{url}"', s, count=1, flags=re.M)
        st, en, src = block(s, "source")
        lines = [l for l in src.split("\n") if "$_fork_series" not in l and "/releases/download/series/" not in l
                 and not re.search(r"\d{4}-.*\.patch\s*$", l)]
        at = next(i for i, l in enumerate(lines) if l.strip()) + 1
        lines[at:at] = [f"\t{name}::$_fork_series"]
        s = s[:st] + "\n".join(lines) + s[en:]
        patches = [name]
    elif a.patches:
        for f in sorted(os.listdir(a.patches)):
            if re.match(r"^\d{4}-.*\.patch$", f):
                shutil.copy(os.path.join(a.patches, f), a.recipe)
    else:
        git(a.tree, "format-patch", "--zero-commit", "--no-signature", "--no-numbered", "--quiet",
            "-o", os.path.abspath(a.recipe), f"{base}..{tip}")
    if not re.search(r"^_fork_series=", s, re.M):
        s = put_patches(s, a, tip)
    else:
        print(f"{apkbuild}: series asset {patches[0]}")
    return finish(s, a, tip, apkbuild)


def put_patches(s, a, tip):
    patches = sorted(f for f in os.listdir(a.recipe) if re.match(r"^\d{4}-.*\.patch$", f))
    if not patches:
        sys.exit(f"no patches for {a.branch} ({tip[:12]})")

    # source=: the series where the old one was (or after the first line: the tarball)
    st, en, src = block(s, "source")
    def is_patch(l):
        return re.search(r"\d{4}-.*\.patch\s*$", l)
    lines = src.split("\n")
    keep = [l for l in lines if not is_patch(l)]
    first = next((i for i, l in enumerate(lines) if is_patch(l)), None)
    if first is not None:
        at = len([l for l in lines[:first] if not is_patch(l)])
    else:
        at = next(i for i, l in enumerate(keep) if l.strip()) + 1
    keep[at:at] = [f"\t{p}" for p in patches]
    return s[:st] + "\n".join(keep) + s[en:]


def finish(s, a, tip, apkbuild):
    for var, val in (("_fork_branch", a.branch), ("_fork_commit", tip)):
        if re.search(rf"^{var}=", s, re.M):
            s = re.sub(rf"^{var}=.*$", f"{var}={val}", s, count=1, flags=re.M)
        else:
            s = re.sub(r"^(pkgrel=.*)$", rf"\1\n{var}={val}", s, count=1, flags=re.M)

    # sha512sums
    known = {}
    for f in [apkbuild] + ([a.sums_from] if a.sums_from else []):
        t = open(f).read() if f != apkbuild else s
        m = re.search(r'^sha512sums="(.*?)"', t, re.M | re.S)
        for l in (m.group(1) if m else "").split("\n"):
            if l.strip():
                h, n = l.split(None, 1)
                known.setdefault(n.strip(), h)
    expand = shell_vars(s)
    sums = []
    entries = [e for l in block(s, "source")[2].split("\n") for e in expand(l.strip()).split()]
    for l in entries:
        name = l.split("::")[0] if "::" in l else os.path.basename(l)
        local = os.path.join(a.recipe, name)
        if "://" not in l:
            sums.append(f"{sha512(local)}  {name}")
        elif name in known:
            sums.append(f"{known[name]}  {name}")
        else:
            url = l.split("::", 1)[1] if "::" in l else l
            print(f"downloading {url} for its sha512")
            h = hashlib.sha512()
            with urllib.request.urlopen(url) as r:
                for b in iter(lambda: r.read(1 << 20), b""):
                    h.update(b)
            sums.append(f"{h.hexdigest()}  {name}")
    st, en, _ = block(s, "sha512sums")
    s = s[:st] + "\n" + "\n".join(sums) + "\n" + s[en:]
    open(apkbuild, "w").write(s)
    ver = field(s, r"^pkgver=(\S+)", "pkgver=")
    rel = field(s, r"^pkgrel=(\d+)", "pkgrel=")
    n = len([e for e in entries if re.search(r"\d{4}-.*\.patch$", e)])
    what = f"{n} patches" if n else "the series asset"
    print(f"{apkbuild}: {ver}-r{rel}, {what} of {a.branch} ({tip[:12]})")


if __name__ == "__main__":
    main()
