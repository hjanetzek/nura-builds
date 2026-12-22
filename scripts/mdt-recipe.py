#!/usr/bin/env python3
"""MicroDexed-touch's recipe for a ref of github.com/hjanetzek/mdt (testing builds, mdt-testing.yml).

Rewrites aports/engines/microdexed-touch/APKBUILD in place (the CI checkout, not committed):
- _mdt: the ref's commit; _teensy, _amidi: the submodule commits it records (circle-stdlib, the Pi
  build's, isn't used by the Linux build since mdt 848ac000)
- depends, makedepends, subpackages, build() and package(): from mdt's own
  port/packaging/alpine/APKBUILD at that commit (a testing branch may change the build); source=,
  builddir and prepare() stay nura-builds' (the archives where the submodules are)
- pkgver: mdt's pkgver with its _git date replaced by the commit's time (_gitYYYYMMDDhhmmss),
  pkgrel 0: newer than the main repository's builds of the same base version, and each testing
  commit its own version
- sha512sums: of the downloaded archives

With --release (mdt-release.yml): pkgver and pkgrel as mdt's APKBUILD has them, and the recipe is
only rewritten when that version is newer than the recipe's (prints newer=1 or newer=0).

Usage: mdt-recipe.py [--release] REF [RECIPE]   (gh with a token for the API; prints KEY=VALUE
lines for $GITHUB_OUTPUT: sha, version, newer)
"""
import hashlib, json, re, subprocess, sys, urllib.request

REPO = "hjanetzek/mdt"


def gh(path):
    return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True,
                                     text=True).stdout)


def raw(repo, sha, path):
    d = gh(f"repos/{repo}/contents/{path}?ref={sha}")
    import base64
    return base64.b64decode(d["content"]).decode()


def sha512_url(url):
    h = hashlib.sha512()
    with urllib.request.urlopen(url, timeout=600) as r:
        while True:
            b = r.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def var(text, name):
    """a shell assignment name="..." (possibly multi-line) or name=word"""
    m = re.search(rf'^{name}="(.*?)"', text, re.M | re.S) or re.search(rf"^{name}=(\S*)", text, re.M)
    return m.group(1) if m else None


def func(text, name):
    m = re.search(rf"^{name}\(\) \{{\n.*?^\}}\n", text, re.M | re.S)
    if not m:
        sys.exit(f"{name}() missing in mdt's APKBUILD")
    return m.group(0)


def vkey(pkgver, pkgrel):
    """a sort key for our versions (2.0.13_git20261127, r119), as apk orders them: numbers
    numerically; _alpha/_beta/_pre/_rc below the plain version, _git/_p and others above it; the
    pkgrel last"""
    pre = ("alpha", "beta", "pre", "rc")
    key = []
    for t in re.findall(r"\d+|[a-z]+", pkgver):
        if t.isdigit():
            key.append((2, int(t)))
        else:  # pre-release suffixes below the plain version, post-release ones (_git, _p) above
            key.append((0 if t in pre else 4, t))
    return key + [(3, int(pkgrel))]


def main():
    args = [a for a in sys.argv[1:] if a != "--release"]
    release = "--release" in sys.argv[1:]
    ref = args[0]
    recipe = args[1] if len(args) > 1 else "aports/engines/microdexed-touch/APKBUILD"
    c = gh(f"repos/{REPO}/commits/{ref}")
    sha = c["sha"]
    stamp = re.sub(r"\D", "", c["commit"]["committer"]["date"])[:14]  # YYYYMMDDhhmmss
    sub = {}
    for name in ("teensy-audio", "arduino_midi_library"):
        sub[name] = gh(f"repos/{REPO}/contents/{name}?ref={sha}")["sha"]
    up = raw(REPO, sha, "port/packaging/alpine/APKBUILD")

    s = open(recipe).read()
    pkgver = var(up, "pkgver")
    if not pkgver:
        sys.exit("no pkgver in mdt's APKBUILD")
    if release:
        pkgrel = var(up, "pkgrel") or "0"
        cur = (var(s, "pkgver"), var(s, "pkgrel") or "0")
        newer = vkey(pkgver, pkgrel) > vkey(*cur)
        print(f"sha={sha}")
        print(f"version={pkgver}-r{pkgrel}")
        print(f"current={cur[0]}-r{cur[1]}")
        print(f"newer={int(newer)}")
        if not newer:
            return
        version = pkgver
    else:
        version = re.sub(r"_git\d+", "", pkgver) + f"_git{stamp}"
        pkgrel = "0"
    s = re.sub(r"^pkgver=.*$", f"pkgver={version}", s, count=1, flags=re.M)
    s = re.sub(r"^pkgrel=.*$", f"pkgrel={pkgrel}", s, count=1, flags=re.M)
    # Circle (recipes up to r121, mdt 75ca142): the Linux build doesn't use it since mdt 848ac000;
    # its variable, source, checksum and prepare() lines go (idempotent)
    s = re.sub(r"^_circle=.*\n", "", s, flags=re.M)
    s = re.sub(r"^\s*circle-\$_circle\.tar\.gz::.*\n", "", s, flags=re.M)
    s = re.sub(r'^\s*mkdir -p "\$builddir"/circle-stdlib/libs\n', "", s, flags=re.M)
    s = re.sub(r'^\s*mv "\$srcdir"/circle-\$_circle .*\n', "", s, flags=re.M)
    s = s.replace("for d in teensy-audio arduino_midi_library circle-stdlib; do",
                  "for d in teensy-audio arduino_midi_library; do")
    for name, val in (("_mdt", sha), ("_teensy", sub["teensy-audio"]),
                      ("_amidi", sub["arduino_midi_library"])):
        s, n = re.subn(rf"^{name}=.*$", f"{name}={val}", s, count=1, flags=re.M)
        assert n == 1, name
    for name in ("depends", "makedepends", "subpackages"):
        v = var(up, name)
        if v is not None:
            s, n = re.subn(rf'^{name}=".*?"', f'{name}="{v}"', s, count=1, flags=re.M | re.S)
            assert n == 1, name
    for name in ("build", "package"):
        s = s.replace(func(s, name), func(up, name), 1)

    urls = [
        (f"mdt-{sha}.tar.gz", f"https://github.com/{REPO}/archive/{sha}.tar.gz"),
        (f"teensy-audio-{sub['teensy-audio']}.tar.gz",
         f"https://github.com/hjanetzek/teensy-audio/archive/{sub['teensy-audio']}.tar.gz"),
        (f"arduino_midi_library-{sub['arduino_midi_library']}.tar.gz",
         "https://github.com/FortySevenEffects/arduino_midi_library/archive/"
         f"{sub['arduino_midi_library']}.tar.gz"),
    ]
    sums = "\n".join(f"{sha512_url(u)}  {f}" for f, u in urls)
    s, n = re.subn(r'^sha512sums="\n.*?\n"', f'sha512sums="\n{sums}\n"', s, count=1, flags=re.M | re.S)
    assert n == 1, "sha512sums"
    open(recipe, "w").write(s)
    if not release:
        print(f"sha={sha}")
        print(f"version={version}-r0")


if __name__ == "__main__":
    main()
