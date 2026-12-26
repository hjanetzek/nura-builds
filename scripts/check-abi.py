#!/usr/bin/env python3
"""Published packages whose dependencies can't be installed any more (docs/ci-plan.md "ABI and
dependency check"): for each package of the release, every dependency (D:) that no package of the
channel's repositories (default: Alpine edge main, community, testing, postmarketOS edge and its
systemd extra repository) nor the release itself provides in a fitting version. That catches a
soname change in Alpine (so:libicuuc.so.77: ICU, Boost, OpenSSL, ...) and a version move such as
python3 3.14 -> 3.15 (python3~3.14), also pc:/cmd:/py3.X: provides and pkg=ver, >=, <, ~
constraints, compared as apk does (apkindex.version_compare). Conflicts (!pkg) are never
missing. Prints the origins (recipe directories) to rebuild, one per line, on stdout, and per
origin the reasons on stderr ("  <origin>: so:libicuuc.so.77 gone; python3~3.14: only python3
3.15.3-r0"); update-check.yml starts sets.yml for them (or reports them).

Usage: check-abi.py ARCH [RELEASE_INDEX] [--release TAG] [--mirror URL]...
  RELEASE_INDEX   the release's APKINDEX.tar.gz (default: downloaded with gh from release TAG)
  --release TAG   the release (default: ARCH, edge's "<arch>")
  --mirror URL    a repository to check against, without "/<arch>" (repeatable; replaces the
                  default list, as does ABI_MIRRORS="URL URL ..." in the environment): another
                  channel passes its own
"""
import os
import subprocess
import sys
import tempfile
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apkindex  # noqa: E402

# The repositories of channel edge
EDGE_MIRRORS = [
    "https://dl-cdn.alpinelinux.org/alpine/edge/main",
    "https://dl-cdn.alpinelinux.org/alpine/edge/community",
    "https://dl-cdn.alpinelinux.org/alpine/edge/testing",
    "https://mirror.postmarketos.org/postmarketos/master",
    "https://mirror.postmarketos.org/postmarketos/extra-repos/systemd/master",
]


def add_provides(provided, path):
    """provided: name -> [(version or None for an unversioned provide, package, its version)]"""
    for b in apkindex.read_index(path)[1]:
        pkg, ver = apkindex.field(b, "P"), apkindex.field(b, "V")
        provided.setdefault(pkg, []).append((ver, pkg, ver))
        for p in (apkindex.field(b, "p") or "").split():
            name, _, pver = p.partition("=")
            provided.setdefault(name, []).append((pver or None, pkg, ver))


def unsatisfied(dep, provided):
    """The reason dep can't be installed, or None"""
    conflict, name, op, want = apkindex.parse_dep(dep)
    if conflict:
        return None
    cands = provided.get(name, [])
    if not cands:
        return f"{dep} gone"
    if not op:
        return None
    # apk: an unversioned provide never satisfies a versioned dependency
    if any(v is not None and apkindex.version_satisfies(v, op, want) for v, _, _ in cands):
        return None
    have = sorted({f"{pkg} {v}" if pkg == name else f"{pkg} ({name}={v})"
                   for v, pkg, _ in cands if v is not None})
    return f"{dep}: only {', '.join(have[:3])}{' ...' if len(have) > 3 else ''}" if have \
        else f"{dep}: only unversioned provides"


def main(argv):
    args, mirrors, tag = [], [], None
    it = iter(argv[1:])
    for a in it:
        if a == "--mirror":
            mirrors.append(next(it))
        elif a == "--release":
            tag = next(it)
        else:
            args.append(a)
    if not args:
        sys.exit(__doc__)
    arch = args[0]
    mirrors = mirrors or os.environ.get("ABI_MIRRORS", "").split() or EDGE_MIRRORS
    tmp = tempfile.mkdtemp()
    if len(args) > 1:
        release = args[1]
    else:
        subprocess.run(["gh", "release", "download", tag or arch, "-p", "APKINDEX.tar.gz",
                        "-D", tmp], check=True)
        release = os.path.join(tmp, "APKINDEX.tar.gz")
    provided = {}
    add_provides(provided, release)
    for i, m in enumerate(mirrors):
        p = os.path.join(tmp, f"{i}.tar.gz")
        req = urllib.request.Request(f"{m}/{arch}/APKINDEX.tar.gz",
                                     headers={"User-Agent": "nura-builds-abi-check"})
        try:
            with urllib.request.urlopen(req, timeout=60) as r, open(p, "wb") as f:
                f.write(r.read())
        except Exception as e:
            # without one of the indexes everything it provides would look missing
            sys.exit(f"::error::{m}/{arch}: {e}")
        add_provides(provided, p)

    broken = {}
    for b in apkindex.read_index(release)[1]:
        deps = (apkindex.field(b, "D") or "").split()
        reasons = [r for r in (unsatisfied(d, provided) for d in deps) if r]
        if reasons:
            origin = apkindex.field(b, "o") or apkindex.field(b, "P")
            for r in reasons:
                broken.setdefault(origin, {}).setdefault(r, None)  # ordered set
    for origin, reasons in sorted(broken.items()):
        print(origin)
        print(f"  {origin}: {'; '.join(reasons)}", file=sys.stderr)


if __name__ == "__main__":
    main(sys.argv)
